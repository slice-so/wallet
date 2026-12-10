import {
  type Address,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex,
  isAddressEqual
} from "viem"
import { sliceWalletKernelAddresses } from "./protocol/constants"
import { getSliceWalletEvictableModules } from "./protocol/evictableModules"
import {
  encodeKernelPermissionUninstallCalls,
  kernelAccountAbi,
  kernelModuleType
} from "./protocol/kernel"
import type { SliceKernelPolicy } from "./protocol/types/kernel"
import {
  encodeSliceWalletAccountStateRead,
  SliceWalletAccountStateScopeError
} from "./rotation/state"
import type {
  SliceWalletAccountChangeScope,
  SliceWalletAccountEviction,
  SliceWalletAccountStateWithoutDigest
} from "./types/rotation"

/**
 * The most grant-signing permissions one change reads and uninstalls on a
 * chain: two calls each, beside its own calls and the target's markers in
 * one batch.
 */
export const sliceWalletAccountEvictionPermissionLimit = 4

/**
 * The most members a WeightedSigner of a permission a change uninstalls may
 * have: the most guardians a recovery method has, whose uninstall the
 * change's gas covers.
 */
const evictableSignerWeight = 16

const sameAddress = (left: Address, right: Address) =>
  isAddressEqual(left, right)

/** The kind of each of Slice's policies a grant-signing permission may hold. */
const policyKinds = (chainId: number) =>
  new Map<string, SliceKernelPolicy["kind"]>([
    ...getSliceWalletEvictableModules(chainId).grantSignaturePolicies.map(
      (address) => [address.toLowerCase(), "grant-signature"] as const
    ),
    [sliceWalletKernelAddresses.gasPolicy.toLowerCase(), "gas"],
    [sliceWalletKernelAddresses.rateLimitPolicy.toLowerCase(), "rate-limit"],
    [sliceWalletKernelAddresses.timestampPolicy.toLowerCase(), "timestamp"]
  ])

/**
 * `scope` with what `getSliceWalletAccountEvictions` reads on `chainIds`
 * besides, in the same read: whether `account` has Slice's ParentExecutor
 * installed, and the permissions of `permissionIds` (the grant-signing
 * permissions the index holds of the account, at most
 * `sliceWalletAccountEvictionPermissionLimit`), each one's modules. What
 * doesn't fit one state read is left out, the permissions first: the read
 * never grows past what it holds for them.
 */
export const withSliceWalletAccountEvictionScope = (
  scope: SliceWalletAccountChangeScope,
  {
    account,
    chainIds,
    readParents,
    permissionIds = []
  }: {
    account: Address
    chainIds: readonly number[]
    /** Read the parent of each installed ParentExecutor. */
    readParents?: boolean
    permissionIds?: readonly Hex[]
  }
): SliceWalletAccountChangeScope => {
  const executors = [
    ...new Set(
      [
        ...(scope.executors ?? []),
        ...chainIds.flatMap(
          (chainId) => getSliceWalletEvictableModules(chainId).executors
        )
      ].map((executor) => executor.toLowerCase() as Address)
    )
  ].sort()
  const permissions = [
    ...new Set([
      ...scope.permissionIds.map((id) => id.toLowerCase() as Hex),
      ...permissionIds
        .slice(0, sliceWalletAccountEvictionPermissionLimit)
        .map((id) => id.toLowerCase() as Hex)
    ])
  ].sort()
  const links = {
    ...scope,
    executors,
    ...(readParents ? { readExecutorParents: true } : {})
  }
  const fitting = [{ ...links, permissionIds: permissions }, links].find(
    (covered) => {
      try {
        encodeSliceWalletAccountStateRead({ account, scope: covered })
        return true
      } catch (error) {
        if (error instanceof SliceWalletAccountStateScopeError) return false
        throw error
      }
    }
  )
  return fitting ?? scope
}

/**
 * What a change uninstalls on one chain that Slice ID never installs on a
 * person's account, from that chain's state (read through
 * `withSliceWalletAccountEvictionScope`), each whole, in this order:
 *
 * 1. each of Slice's ParentExecutors installed: the parent account's link;
 * 2. each permission of `permissionIds` Kernel holds with Slice's
 *    GrantSignaturePolicy: its policies, then its signer.
 *
 * A permission is uninstalled only where each of its modules is one of
 * Slice's whose uninstall the change's gas covers: a WeightedSigner of at
 * most 16 members, a co-signed session or WebAuthn signer, Slice's
 * grant-signature, gas, rate-limit and timestamp policies, and no scoped
 * hook. Any other stays. Nothing is uninstalled where the account has no
 * code.
 */
export const getSliceWalletAccountEvictions = ({
  account,
  chainId,
  permissionIds = [],
  state
}: {
  account: Address
  chainId: number
  permissionIds?: readonly Hex[]
  state: SliceWalletAccountStateWithoutDigest
}): SliceWalletAccountEviction[] => {
  if (!state.deployed) return []
  const { executors, grantSignaturePolicies } =
    getSliceWalletEvictableModules(chainId)
  const parents = (state.executors ?? [])
    .filter((module) =>
      executors.some((executor) => sameAddress(executor, module))
    )
    .map(
      (module): SliceWalletAccountEviction => ({
        calls: [
          {
            data: encodeFunctionData({
              abi: kernelAccountAbi,
              // Kernel hands ParentExecutor no data: it clears the link
              // of the account calling it.
              args: [
                kernelModuleType.executor,
                module,
                encodeAbiParameters(
                  [{ type: "bytes" }, { type: "bytes" }],
                  ["0x", "0x"]
                )
              ],
              functionName: "uninstallModule"
            }),
            to: account,
            value: 0n
          }
        ],
        kind: "parent",
        module
      })
    )
  const kinds = policyKinds(chainId)
  const signers = [
    sliceWalletKernelAddresses.cosignedSessionSigner,
    sliceWalletKernelAddresses.webAuthnSigner,
    sliceWalletKernelAddresses.weightedSigner
  ]
  const grants = [
    ...new Set(permissionIds.map((id) => id.toLowerCase() as Hex))
  ].flatMap((permissionId): SliceWalletAccountEviction[] => {
    const held = state.permissions.get(permissionId)
    if (
      held === undefined ||
      !held.installed ||
      held.hook !== undefined ||
      !held.policies.some((policy) =>
        grantSignaturePolicies.some((grant) => sameAddress(grant, policy))
      ) ||
      !held.policies.every((policy) => kinds.has(policy.toLowerCase())) ||
      !signers.some((signer) => sameAddress(signer, held.signer)) ||
      (sameAddress(held.signer, sliceWalletKernelAddresses.weightedSigner) &&
        (held.signerWeight === undefined ||
          held.signerWeight > evictableSignerWeight))
    )
      return []
    return [
      {
        calls: encodeKernelPermissionUninstallCalls(account, {
          id: permissionId,
          policies: held.policies.map((address) => ({
            address,
            data: "0x",
            kind: kinds.get(address.toLowerCase()) ?? "grant-signature"
          })),
          signer: { address: held.signer, data: "0x" }
        }),
        kind: "grant-signing",
        permissionId
      }
    ]
  })
  return [...parents, ...grants]
}
