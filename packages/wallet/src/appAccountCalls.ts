import {
  cosignedSessionSignerAbi,
  scopedCallPolicyAbi,
  weightedSignerAbi
} from "@slicekit/abi/wallet"
import {
  type Address,
  concat,
  decodeAbiParameters,
  decodeFunctionData,
  encodeAbiParameters,
  type Hex,
  hexToBytes,
  isAddressEqual,
  keccak256,
  pad,
  size,
  slice,
  toFunctionSelector,
  zeroAddress
} from "viem"
import { multicall } from "viem/actions"
import { getAction } from "viem/utils"
import {
  sliceWalletKernelAddresses,
  sliceWalletPermit2Address
} from "./protocol/index"
import {
  getKernelPermissionHookTarget,
  getKernelPermissionValidationId,
  kernelCallPolicyPermissionsAbiParameter,
  kernelModuleType,
  kernelPermissionExecuteSelector,
  kernelValidationInfoAbi,
  kernelValidationManagementAbi
} from "./protocol/kernel"
import { getSliceWalletSignerId } from "./protocol/ownerKey"
import {
  encodeSliceWalletAppGrantSignerData,
  sliceWalletPermit2LockdownAbi
} from "./protocol/permission"
import { verifySliceWalletSessionKeyProof } from "./protocol/sessionKey"
import { isSliceWalletInfrastructureTarget } from "./protocol/walletInfrastructure"
import type { SliceWalletPublicClient } from "./types/account"
import type { SliceWalletGrantRevocationProof } from "./types/frame"

/** Why an app's call on the account or a wallet contract is refused. */
export const sliceWalletAppAccountCallRefusal =
  "Apps can't change your account's settings. Nothing was signed."

/**
 * Policies that make a permission something other than an app's grant: a
 * recovery method's (TimelockPolicy).
 */
const nonGrantPolicies = [sliceWalletKernelAddresses.timelockPolicy]

type Uninstall = { module: Address; moduleType: bigint; permissionId: Hex }

const revocationProofTag = "Slice grant revocation"

/**
 * What a grant's session key signs to revoke that grant through the root
 * window: the chain, the account, the permission and the exact call data of
 * the operation. The key signs their keccak-256 with leanSPHINCS
 * (`verifySliceWalletSessionKeyProof`), an app grant's and a co-signed key's
 * alike. It binds nothing else, so it can only ever serve that one
 * operation's revocation.
 */
export const getSliceWalletGrantRevocationProofMessage = ({
  account,
  callData,
  chainId,
  permissionId
}: {
  account: Address
  callData: Hex
  chainId: number
  permissionId: Hex
}) =>
  keccak256(
    encodeAbiParameters(
      [
        { type: "string" },
        { type: "uint256" },
        { type: "address" },
        { type: "bytes4" },
        { type: "bytes32" }
      ],
      [
        revocationProofTag,
        BigInt(chainId),
        account,
        permissionId,
        keccak256(callData)
      ]
    )
  )

/**
 * The grants an operation's calls on the account and its wallet contracts
 * revoke, read from the calls alone, or null when any of them is something
 * else: only whole-permission uninstalls (each permission's modules in one
 * block, its signer last). Calls to anything else are not read, but never
 * fall inside a block; with none on the account, the list is empty.
 *
 * What the calls name still has to be checked against the chain and the
 * grants' keys: `assertSliceWalletAppAccountCalls`.
 */
export const readSliceWalletGrantRevocation = ({
  account,
  calls
}: {
  account: Address
  calls: readonly { data?: Hex; to: Address; value?: bigint }[]
}): readonly { id: Hex; uninstalls: readonly Uninstall[] }[] | null => {
  const uninstalls: Uninstall[] = []
  for (const call of calls) {
    if (!isSliceWalletInfrastructureTarget({ account, target: call.to })) {
      // Kernel keeps a permission until its signer goes, and its policy
      // refusing message signatures goes first: nothing runs in between.
      const open = uninstalls.at(-1)
      if (open !== undefined && open.moduleType !== kernelModuleType.signer)
        return null
      continue
    }
    if (!isAddressEqual(call.to, account) || (call.value ?? 0n) !== 0n)
      return null
    let decoded: ReturnType<
      typeof decodeFunctionData<typeof kernelValidationManagementAbi>
    >
    try {
      decoded = decodeFunctionData({
        abi: kernelValidationManagementAbi,
        data: call.data ?? "0x"
      })
    } catch {
      return null
    }
    if (decoded.functionName !== "uninstallModule") return null
    const [moduleType, module, deInitData] = decoded.args
    if (
      moduleType !== kernelModuleType.policy &&
      moduleType !== kernelModuleType.signer &&
      moduleType !== kernelModuleType.hook
    )
      return null
    let installData: Hex
    let internalData: Hex
    try {
      ;[installData, internalData] = decodeAbiParameters(
        [{ type: "bytes" }, { type: "bytes" }],
        deInitData
      )
    } catch {
      return null
    }
    const hook = moduleType === kernelModuleType.hook
    // A scoped hook is keyed by its target, the permission's validation id
    // behind its scope; a policy and a signer by the permission id.
    if (size(installData) < 32 || size(internalData) < (hook ? 22 : 4))
      return null
    const permissionId = slice(internalData, hook ? 2 : 0, hook ? 6 : 4)
    const expectedInternal = hook
      ? getKernelPermissionHookTarget(permissionId)
      : moduleType === kernelModuleType.signer
        ? concat([permissionId, kernelPermissionExecuteSelector])
        : permissionId
    if (
      internalData.toLowerCase() !== expectedInternal.toLowerCase() ||
      slice(installData, 0, 32).toLowerCase() !==
        pad(hook ? expectedInternal : permissionId, {
          dir: "right",
          size: 32
        }).toLowerCase()
    )
      return null
    uninstalls.push({ module, moduleType, permissionId })
  }
  // Each permission's uninstalls form one block that ends with its signer.
  const permissions: { id: Hex; uninstalls: Uninstall[] }[] = []
  for (const uninstall of uninstalls) {
    const last = permissions.at(-1)
    if (
      last !== undefined &&
      last.id.toLowerCase() === uninstall.permissionId.toLowerCase() &&
      last.uninstalls.at(-1)?.moduleType !== kernelModuleType.signer
    ) {
      last.uninstalls.push(uninstall)
      continue
    }
    if (
      permissions.some(
        ({ id }) => id.toLowerCase() === uninstall.permissionId.toLowerCase()
      )
    )
      return null
    permissions.push({ id: uninstall.permissionId, uninstalls: [uninstall] })
  }
  if (
    permissions.some(
      ({ uninstalls: block }) =>
        block.at(-1)?.moduleType !== kernelModuleType.signer
    )
  )
    return null
  return permissions
}

const permit2RuleHash = keccak256(
  concat([
    "0x00",
    sliceWalletPermit2Address,
    toFunctionSelector("approve(address,address,uint160,uint48)")
  ])
)
const lockdownSelector = toFunctionSelector(sliceWalletPermit2LockdownAbi[0])

const clearsPermit2 = (
  encoded: Hex,
  calls: readonly { data?: Hex; to: Address; value?: bigint }[]
) => {
  if (encoded === "0x") return true
  try {
    const [, rules] = decodeAbiParameters(
      [
        kernelCallPolicyPermissionsAbiParameter.components[3],
        kernelCallPolicyPermissionsAbiParameter.components[4]
      ],
      encoded
    )
    const addressAt = (offset: bigint) => {
      const [rule, extra] = rules.filter((rule) => rule.offset === offset)
      const word = rule?.params[0]
      if (
        extra ||
        rule?.condition !== 0 ||
        rule.params.length !== 1 ||
        !word ||
        !/^0x0{24}/.test(word)
      )
        return null
      return slice(word, 12)
    }
    const token = addressAt(0n)
    const spender = addressAt(32n)
    if (!token || !spender) return false
    return calls.some((call) => {
      if (
        !isAddressEqual(call.to, sliceWalletPermit2Address) ||
        (call.value ?? 0n) !== 0n ||
        !call.data?.toLowerCase().startsWith(lockdownSelector)
      )
        return false
      const { args } = decodeFunctionData({
        abi: sliceWalletPermit2LockdownAbi,
        data: call.data
      })
      return args[0].some(
        (pair) =>
          isAddressEqual(pair.token, token) &&
          isAddressEqual(pair.spender, spender)
      )
    })
  } catch {
    return false
  }
}

/**
 * Refuses an app's operation that calls the account or a wallet contract,
 * unless those calls only revoke app grants the app itself holds, as the
 * chain has them now:
 *
 * - each uninstalled permission is installed, with an app grant's signer and
 *   none of a recovery method's policies, and the calls uninstall its scoped
 *   hook, where it has one, every one of its policies (last installed first)
 *   and then its signer, so the operation never leaves a grant with fewer
 *   policies or without its hook;
 * - each comes with a proof signed by the grant's own session key, as its
 *   signer keeps it, over `getSliceWalletGrantRevocationProofMessage` for this
 *   operation's call data.
 *
 * An unused grant is never on the chain: deleting its key ends it. A burn of
 * the shared install-nonce key, which would void every app's unused grants,
 * is Slice ID's alone. It reads the chain once, and only for an operation
 * that calls the account.
 */
export const assertSliceWalletAppAccountCalls = async ({
  account,
  callData,
  calls,
  chainId,
  client,
  proofs = []
}: {
  account: Address
  /** The operation's call data, which each proof binds. */
  callData: Hex
  calls: readonly { data?: Hex; to: Address; value?: bigint }[]
  chainId: number
  client: SliceWalletPublicClient
  proofs?: readonly SliceWalletGrantRevocationProof[]
}) => {
  const permissions = readSliceWalletGrantRevocation({ account, calls })
  if (permissions === null) throw new Error(sliceWalletAppAccountCallRefusal)
  if (permissions.length === 0) return
  // Each permission's modules, signer records and Permit2 rule in one read.
  const reads = await getAction(
    client,
    multicall,
    "multicall"
  )({
    allowFailure: true,
    batchSize: 0,
    contracts: permissions.flatMap(({ id }) => {
      const key = pad(id, { dir: "right", size: 32 })
      return [
        {
          abi: kernelValidationInfoAbi,
          address: account,
          args: [getKernelPermissionValidationId(id)],
          functionName: "validationInfo"
        },
        {
          abi: weightedSignerAbi,
          address: sliceWalletKernelAddresses.weightedSigner,
          args: [key, account],
          functionName: "configurationHash"
        },
        {
          abi: cosignedSessionSignerAbi,
          address: sliceWalletKernelAddresses.cosignedSessionSigner,
          args: [key, account],
          functionName: "configuration"
        },
        {
          abi: scopedCallPolicyAbi,
          address: sliceWalletKernelAddresses.scopedCallPolicy,
          args: [key, permit2RuleHash, account],
          functionName: "encodedPermissions"
        }
      ] as const
    })
  })
  let afterSigner = 0
  for (const [index, { id, uninstalls }] of permissions.entries()) {
    // Each block of account calls is contiguous and ends with its signer.
    for (const call of calls.slice(afterSigner)) {
      if (isAddressEqual(call.to, account)) break
      afterSigner++
    }
    afterSigner += uninstalls.length
    const [validation, appGrantKey, cosignedKey, permit2] = reads.slice(
      index * 4,
      index * 4 + 4
    )
    if (validation?.status !== "success")
      throw new Error(sliceWalletAppAccountCallRefusal)
    const info = validation.result as {
      installed: boolean
      policies: readonly Address[]
      scopedExecutionHook: Address
      signer: Address
    }
    // Kernel removes a permission's hook first, then its policies, last
    // installed first, then its signer.
    const expected = [
      ...(isAddressEqual(info.scopedExecutionHook, zeroAddress)
        ? []
        : [
            {
              module: info.scopedExecutionHook,
              moduleType: kernelModuleType.hook
            }
          ]),
      ...[...info.policies].reverse().map((module) => ({
        module,
        moduleType: kernelModuleType.policy
      })),
      { module: info.signer, moduleType: kernelModuleType.signer }
    ]
    const whole =
      expected.length === uninstalls.length &&
      expected.every(({ module, moduleType }, at) => {
        const uninstall = uninstalls[at]
        return (
          uninstall !== undefined &&
          uninstall.moduleType === moduleType &&
          isAddressEqual(uninstall.module, module)
        )
      })
    const keyRead = isAddressEqual(
      info.signer,
      sliceWalletKernelAddresses.weightedSigner
    )
      ? appGrantKey
      : isAddressEqual(
            info.signer,
            sliceWalletKernelAddresses.cosignedSessionSigner
          )
        ? cosignedKey
        : undefined
    const proof = proofs.find(
      ({ permissionId }) => permissionId.toLowerCase() === id.toLowerCase()
    )
    const message = hexToBytes(
      getSliceWalletGrantRevocationProofMessage({
        account,
        callData,
        chainId,
        permissionId: id
      })
    )
    // The proof names its key: an app grant's configuration on chain is that
    // key's alone, and a co-signed key's id is on chain.
    const proven = async () => {
      if (proof === undefined || keyRead?.status !== "success") return false
      const { signature, signer } = proof
      if (keyRead === appGrantKey) {
        let configuration: Hex
        try {
          configuration = keccak256(encodeSliceWalletAppGrantSignerData(signer))
        } catch {
          return false
        }
        if (configuration !== keyRead.result) return false
      } else {
        const [session] = keyRead.result as readonly [Address, Address, boolean]
        if (!isAddressEqual(getSliceWalletSignerId(signer), session))
          return false
      }
      return verifySliceWalletSessionKeyProof({
        message,
        publicKey: signer,
        signature
      })
    }
    if (
      !info.installed ||
      !whole ||
      !info.policies.some((policy) =>
        isAddressEqual(policy, sliceWalletKernelAddresses.scopedCallPolicy)
      ) ||
      permit2?.status !== "success" ||
      !clearsPermit2(permit2.result as Hex, calls.slice(afterSigner)) ||
      info.policies.some((policy) =>
        nonGrantPolicies.some((other) => isAddressEqual(other, policy))
      ) ||
      !(await proven())
    )
      throw new Error(sliceWalletAppAccountCallRefusal)
  }
}
