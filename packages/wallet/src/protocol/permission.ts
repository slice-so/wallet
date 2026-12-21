import {
  type Address,
  concat,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex,
  isAddressEqual,
  parseAbi,
  slice,
  zeroAddress,
  zeroHash
} from "viem"
import { getBlock, multicall, readContract } from "viem/actions"
import { getAction } from "viem/utils"
import { sliceWalletPermit2Address } from "./constants"
import {
  cosignedSessionConfiguration,
  matchesCosignedSession
} from "./cosignedSession"
import { getSliceWalletCheckoutGrantTermsHash } from "./execution/checkoutLimits"
import { kernelAccountAbi } from "./kernel/abi"
import { resolveSliceWalletDeployment } from "./kernel/deploymentProfiles"
import {
  encodeKernelInstallPackagesCall,
  encodeKernelPermissionUninstallCalls,
  getKernelPermissionInstalls
} from "./kernel/permission"
import {
  getKernelPermissionInstallState,
  getKernelPermissionKeyState,
  getKernelPermissionKeyStates
} from "./kernel/permissionState"
import { buildKernelInstallTypedData } from "./kernel/typedData"
import { getSliceWalletSignerId } from "./ownerKey"
import {
  getWalletPermissionId,
  normalizeWalletPolicyDescriptor,
  toWalletPermissionHook,
  toWalletPermissionPolicies
} from "./policy"
import {
  getSliceWalletSessionSignerId,
  readSliceWalletSessionSigner
} from "./sessionKey"
import type { SliceWalletFrameSession } from "./types/frame"
import type { SliceKernelPermissionData } from "./types/kernel"
import type { BuildSliceWalletPermissionEnableTypedDataParameters } from "./types/permission"
import { sliceWalletWeightedSignerInstallParameters } from "./weightedApproval"

/** CosignedSessionSigner's install data: the key's ERC-7913 signer and its co-signer. */
export const encodeSliceWalletCosignedSessionSignerData = ({
  coSignerAddress,
  publicKey
}: {
  coSignerAddress: Address
  publicKey: Hex
}) => {
  readSliceWalletSessionSigner(publicKey)
  return encodeAbiParameters(
    [
      { name: "sessionSigner", type: "bytes" },
      { name: "coSigner", type: "address" }
    ],
    [publicKey, coSignerAddress]
  )
}

/**
 * An app grant's WeightedSigner install data: its one leanSPHINCS key (its
 * signer's id), at weight 1 of a threshold of 1, with no salt. The key signs
 * each operation alone; no co-signer approves it.
 */
export const encodeSliceWalletAppGrantSignerData = (publicKey: Hex) => {
  readSliceWalletSessionSigner(publicKey)
  return encodeAbiParameters(sliceWalletWeightedSignerInstallParameters, [
    [getSliceWalletSignerId(publicKey)],
    [1],
    1,
    zeroHash
  ])
}

/**
 * The co-signer of a checkout or store-management key, which Slice holds and
 * which approves each of the key's operations beside it
 * (CosignedSessionSigner), or null for an app's generic grant, whose key
 * signs alone. The grant kind must agree with the policy when supplied.
 * Throws for a co-signed kind without a co-signer or a generic grant with one.
 */
export const getSliceWalletSessionCoSigner = ({
  coSignerAddress,
  grantKind,
  policy
}: Pick<SliceWalletFrameSession, "coSignerAddress" | "grantKind"> & {
  policy?: SliceWalletFrameSession["policy"]
}) => {
  if (
    policy !== undefined &&
    normalizeWalletPolicyDescriptor(policy).grantKind !== grantKind
  )
    throw new Error("Wallet session kind does not match its policy.")
  if (grantKind === "generic") {
    if (coSignerAddress !== undefined)
      throw new Error("An app's grant has no co-signer.")
    return null
  }
  if (
    coSignerAddress === undefined ||
    isAddressEqual(coSignerAddress, zeroAddress)
  )
    throw new Error(
      "A checkout or store-management key needs Slice's co-signer."
    )
  return coSignerAddress
}

/** The signer and permission derived from the session key and policy, or null if either id disagrees. */
export const resolveSliceWalletSessionIdentity = (
  session: Pick<
    SliceWalletFrameSession,
    "policy" | "publicKey" | "signerId" | "permissionId"
  >
) => {
  const signerId = getSliceWalletSessionSignerId(session.publicKey)
  if (!isAddressEqual(signerId, session.signerId)) return null
  const permissionId = getWalletPermissionId(session.policy, signerId)
  return permissionId.toLowerCase() === session.permissionId.toLowerCase()
    ? { signerId, permissionId }
    : null
}

const createPermissionData = (
  session: SliceWalletFrameSession,
  id = getWalletPermissionId(session.policy, session.signerId)
): SliceKernelPermissionData => {
  const deployment = resolveSliceWalletDeployment({ chainId: session.chainId })
  if (session.grantKind === "checkout" && session.checkout === undefined) {
    throw new Error("Checkout wallet session is missing its terms.")
  }
  const checkout =
    session.grantKind === "checkout" ? session.checkout : undefined
  const coSignerAddress = getSliceWalletSessionCoSigner(session)
  const signer =
    coSignerAddress !== null
      ? {
          address: deployment.manifest.contracts.cosignedSessionSigner.address,
          data: encodeSliceWalletCosignedSessionSignerData({
            coSignerAddress,
            publicKey: session.publicKey
          })
        }
      : {
          address: deployment.manifest.contracts.weightedSigner.address,
          data: encodeSliceWalletAppGrantSignerData(session.publicKey)
        }
  // A browser's key commits to the account's terms it was made under.
  const termsHash =
    checkout === undefined
      ? null
      : getSliceWalletCheckoutGrantTermsHash(checkout)
  const hook = toWalletPermissionHook(session.policy)
  return {
    id,
    policies: toWalletPermissionPolicies(session.policy).map((policy) =>
      termsHash !== null && policy.kind === "timestamp"
        ? { ...policy, data: concat([policy.data, termsHash]) }
        : policy
    ),
    signer,
    ...(hook === undefined ? {} : { hook })
  }
}

export const buildSliceWalletPermissionEnableTypedData = async ({
  address,
  client,
  enableNonce,
  session
}: BuildSliceWalletPermissionEnableTypedDataParameters) => {
  const permission = createPermissionData(session)
  const installNonce =
    enableNonce ??
    (
      await getKernelPermissionInstallState({
        account: address,
        client,
        permission
      })
    ).installNonce
  return buildKernelInstallTypedData({
    account: address,
    chainId: session.chainId,
    nonce: installNonce,
    packages: getKernelPermissionInstalls(permission)
  })
}

export const sliceWalletPermit2LockdownAbi = parseAbi([
  "struct TokenSpenderPair { address token; address spender; }",
  "function lockdown(TokenSpenderPair[] approvals)"
])

const permit2AllowanceAbi = parseAbi([
  "function allowance(address owner, address token, address spender) view returns (uint160 amount, uint48 expiration, uint48 nonce)"
])

/** The allowance this grant can set, and whether it still needs clearing. */
export const getSliceWalletPermit2Revocation = (
  policy: SliceWalletFrameSession["policy"]
) => {
  const rule = policy.calls.find((call) =>
    isAddressEqual(call.target, sliceWalletPermit2Address)
  )
  if (!rule) return null
  const addressAt = (
    rule: SliceWalletFrameSession["policy"]["calls"][number],
    offset: number
  ) => {
    const value = rule.parameterRules.find(
      (parameter) => parameter.offset === offset
    )?.params[0]
    if (value === undefined)
      throw new Error("A Permit2 allowance rule names its token and spender.")
    return slice(value, 12)
  }
  const spender = addressAt(rule, 32)
  const token = addressAt(rule, 0)
  return {
    allowance: {
      abi: permit2AllowanceAbi,
      address: sliceWalletPermit2Address,
      args: [policy.account, token, spender],
      functionName: "allowance"
    } as const,
    // A later expiry belongs to another grant. Permit2 includes the expiry second.
    live: (
      [amount, expiration]: readonly [bigint, number, number],
      timestamp: bigint
    ) =>
      amount > 0n && expiration >= timestamp && expiration <= policy.validUntil,
    lockdown: {
      data: encodeFunctionData({
        abi: sliceWalletPermit2LockdownAbi,
        args: [[{ spender, token }]],
        functionName: "lockdown"
      }),
      to: sliceWalletPermit2Address as Address,
      value: 0n
    }
  }
}

/**
 * The calls that end a session's permission on a chain that holds it: its
 * uninstall, then Permit2's lockdown of the allowances its key may have set.
 */
const encodePermissionEndCalls = (
  account: Address,
  session: SliceWalletFrameSession,
  permission: SliceKernelPermissionData,
  permit2 = getSliceWalletPermit2Revocation(session.policy)
) => [
  ...encodeKernelPermissionUninstallCalls(account, permission),
  ...(permit2 ? [permit2.lockdown] : [])
]

/**
 * The calls that uninstall a session's permission, for one the chain is
 * known to hold: no read. A call for a permission the chain doesn't hold
 * reverts its batch. An app grant's Permit2 allowances are set to zero with
 * it.
 */
export const encodeSliceWalletPermissionUninstallCalls = (
  session: SliceWalletFrameSession
) =>
  encodePermissionEndCalls(
    session.account,
    session,
    createPermissionData(session)
  )

export const buildSliceWalletPermissionUninstallCalls = async ({
  account,
  client,
  session
}: {
  account: Address
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  session: SliceWalletFrameSession
}) => {
  const permission = createPermissionData(session)
  const state = await getKernelPermissionInstallState({
    account,
    client,
    permission
  })
  return {
    calls: state.installed
      ? encodePermissionEndCalls(account, session, permission)
      : [],
    permissionId: permission.id
  }
}

/**
 * A session's execution key as its account holds it (at `blockNumber` when
 * given). A key enabled lazily is `enableable` while the approval signed for
 * `enableNonce` is unspent; one installed without an approval, as a payment
 * installs a checkout key, is `removed` once it is no longer installed.
 */
export const getSliceWalletExecutionKeyState = ({
  blockNumber,
  client,
  enableNonce,
  session
}: {
  blockNumber?: bigint
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  enableNonce?: bigint
  session: SliceWalletFrameSession
}) =>
  getKernelPermissionKeyState({
    account: session.account,
    ...(blockNumber === undefined ? {} : { blockNumber }),
    client,
    ...(enableNonce === undefined ? {} : { enableNonce }),
    permission: createPermissionData(session)
  })

/**
 * Several execution keys of one account, read together at one block (the
 * latest, or `blockNumber`): one code read and one multicall, each key as
 * `getSliceWalletExecutionKeyState` reads it.
 */
export const getSliceWalletExecutionKeyStates = async ({
  blockNumber,
  client,
  keys
}: {
  blockNumber?: bigint
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  keys: readonly { enableNonce?: bigint; session: SliceWalletFrameSession }[]
}) => {
  const [first] = keys
  if (first === undefined) return []
  if (
    keys.some(
      ({ session }) =>
        !isAddressEqual(session.account, first.session.account) ||
        session.chainId !== first.session.chainId
    )
  )
    throw new Error("Execution keys read together must share one account.")
  return getKernelPermissionKeyStates({
    account: first.session.account,
    ...(blockNumber === undefined ? {} : { blockNumber }),
    client,
    keys: keys.map(({ enableNonce, session }) => ({
      ...(enableNonce === undefined ? {} : { enableNonce }),
      permission: createPermissionData(session)
    }))
  })
}

const buildInstallNonceCheckpoint = ({
  account,
  installNonce
}: {
  account: Address
  installNonce: bigint
}) => ({
  data: encodeFunctionData({
    abi: kernelAccountAbi,
    args: [0n, installNonce + 1n],
    functionName: "setNonce"
  }),
  to: account,
  value: 0n
})

/**
 * How one permission is revoked from the account's state (at `blockNumber`
 * when given): uninstalled when installed, and its enable approval burned by
 * the install-nonce checkpoint while the approval is still unspent. `calls`
 * revokes it alone; `alternatives` are what an operation revoking several
 * permissions may use for it (see `areSliceWalletPermissionRevocationCalls`).
 * A permission the account installed itself (`enableNonce` absent), as every
 * Instant checkout key is, has no approval: it is revoked once uninstalled,
 * and never needs the checkpoint. A removed grant with a live Permit2
 * allowance still needs its lockdown.
 */
export const buildSliceWalletPermissionRevocationCalls = async ({
  account,
  blockNumber,
  client,
  enableNonce,
  session
}: {
  account: Address
  blockNumber?: bigint
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  enableNonce?: bigint
  session: SliceWalletFrameSession
}) => {
  const permission = createPermissionData(session)
  const permit2 = getSliceWalletPermit2Revocation(session.policy)
  const block =
    permit2 &&
    (await getAction(
      client,
      getBlock,
      "getBlock"
    )(blockNumber === undefined ? { blockTag: "latest" } : { blockNumber }))
  const at = blockNumber ?? block?.number
  const state = await getKernelPermissionKeyState({
    account,
    ...(at === undefined ? {} : { blockNumber: at }),
    client,
    ...(enableNonce === undefined ? {} : { enableNonce }),
    permission
  })
  const installed = state.status === "installed"
  const checkpoint = buildInstallNonceCheckpoint({
    account,
    installNonce: state.installNonce
  })
  // An app grant's Permit2 allowances end with it, set to zero in the same
  // operation.
  const uninstall = encodePermissionEndCalls(
    account,
    session,
    permission,
    permit2
  )
  const lockdown =
    !installed &&
    permit2 &&
    block &&
    block.timestamp <= session.policy.validUntil &&
    permit2.live(
      await getAction(
        client,
        readContract,
        "readContract"
      )({
        ...permit2.allowance,
        blockNumber: block.number
      }),
      block.timestamp
    )
      ? [permit2.lockdown]
      : []
  const alternatives = {
    checkpoint: [checkpoint],
    ...(lockdown.length ? { lockdown } : {}),
    uninstall
  } as const
  if (
    enableNonce !== undefined &&
    !installed &&
    state.installNonce < enableNonce
  ) {
    throw new Error(
      "Kernel permission enable nonce is ahead of the account install nonce."
    )
  }
  // An install through the approval spends it; a root install doesn't. A
  // permission the account installed itself has none to spend.
  const approvalSpent =
    enableNonce === undefined || state.installNonce > enableNonce
  const revoked = state.status === "removed" && lockdown.length === 0
  return {
    alternatives,
    calls: installed
      ? uninstall
      : [...lockdown, ...(approvalSpent ? [] : [checkpoint])],
    installed,
    /**
     * The checkpoint must burn its still unspent approval, even once it is
     * uninstalled; it is shared by every permission of the account.
     */
    needsCheckpoint: !approvalSpent,
    permissionId: permission.id,
    revoked
  }
}

const matchesCallsAt = (
  calls: readonly { data?: Hex; to: Address; value?: bigint }[],
  offset: number,
  expected: readonly { data: Hex; to: Address; value: bigint }[]
) =>
  expected.length > 0 &&
  expected.length <= calls.length - offset &&
  expected.every((call, index) => {
    const received = calls[offset + index]
    return (
      received !== undefined &&
      isAddressEqual(received.to, call.to) &&
      received.data?.toLowerCase() === call.data.toLowerCase() &&
      (received.value ?? 0n) === call.value
    )
  })

/**
 * Whether one operation's calls are exactly revocations of these permissions
 * of one account, each read from the state before the operation: in the
 * listed order, each permission's uninstall calls (or a remaining Permit2
 * lockdown for an uninstalled permission), the account's
 * install-nonce checkpoint before it, or both; and the checkpoint once more
 * after them all. The checkpoint is shared: it burns every approval still
 * unspent, so a permission never installed may rely on one anywhere in the
 * operation, as one installed by the root does after its uninstall. Only the
 * account's state after the operation shows that each is revoked.
 */
export const areSliceWalletPermissionRevocationCalls = ({
  calls,
  revocations
}: {
  calls: readonly { data?: Hex; to: Address; value?: bigint }[]
  revocations: readonly Pick<
    Awaited<ReturnType<typeof buildSliceWalletPermissionRevocationCalls>>,
    "alternatives"
  >[]
}) => {
  const checkpoint = revocations[0]?.alternatives.checkpoint
  if (
    checkpoint === undefined ||
    revocations.some(
      ({ alternatives }) =>
        alternatives.checkpoint.length !== checkpoint.length ||
        !matchesCallsAt(alternatives.checkpoint, 0, checkpoint)
    )
  )
    return false
  let offset = 0
  let checkpoints = 0
  let uncovered = false
  const takeCheckpoint = () => {
    if (!matchesCallsAt(calls, offset, checkpoint)) return false
    offset += checkpoint.length
    checkpoints += 1
    return true
  }
  for (const { alternatives } of revocations) {
    const burned = takeCheckpoint()
    const uninstalled = matchesCallsAt(calls, offset, alternatives.uninstall)
    if (uninstalled) offset += alternatives.uninstall.length
    else if (alternatives.lockdown) {
      if (!matchesCallsAt(calls, offset, alternatives.lockdown)) return false
      offset += alternatives.lockdown.length
    } else if (!burned) uncovered = true
  }
  takeCheckpoint()
  return offset === calls.length && (!uncovered || checkpoints > 0)
}

const encodePermissionInstallCall = (
  account: Address,
  permission: SliceKernelPermissionData
) => ({
  data: encodeKernelInstallPackagesCall(
    getKernelPermissionInstalls(permission)
  ),
  to: account,
  value: 0n
})

/** The exact account call that installs one session's permission, of any grant kind. */
export const encodeSliceWalletPermissionInstallCall = (
  session: SliceWalletFrameSession
) => encodePermissionInstallCall(session.account, createPermissionData(session))

/** The exact account call that installs one checked checkout permission. */
export const encodeSliceWalletCheckoutPermissionInstallCall = (
  session: SliceWalletFrameSession
) => {
  if (session.grantKind !== "checkout")
    throw new Error("Expected a checkout permission.")
  return encodeSliceWalletPermissionInstallCall(session)
}

/**
 * Whether a decoded account call is exactly this session's canonical install:
 * a zero-value self-call whose calldata commits to every policy, including a
 * checkout limits commitment, and to the signer.
 */
export const isSliceWalletPermissionInstallCall = ({
  call,
  session
}: {
  call: { data?: Hex; to: Address; value?: bigint }
  session: SliceWalletFrameSession
}) => {
  const expected = encodeSliceWalletPermissionInstallCall(session)
  return (
    isAddressEqual(call.to, expected.to) &&
    (call.data ?? "0x").toLowerCase() === expected.data.toLowerCase() &&
    (call.value ?? 0n) === expected.value
  )
}

export const buildSliceWalletPermissionInstallCalls = async ({
  account,
  client,
  session
}: {
  account: Address
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  session: SliceWalletFrameSession
}) => {
  const permission = createPermissionData(session)
  const state = await getKernelPermissionInstallState({
    account,
    client,
    permission
  })
  return {
    calls: state.installed
      ? []
      : [encodePermissionInstallCall(account, permission)],
    permissionId: permission.id
  }
}

/**
 * Whether the account holds this checkout or store-management key. Permission
 * ids are only four bytes. A different key's policy can give it the same id,
 * so the installed modules alone cannot prove which key the signer holds.
 * App grants have no co-signer. Failed reads throw.
 */
export const isSliceWalletCosignedPermissionInstalled = async ({
  client,
  session
}: {
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  session: SliceWalletFrameSession
}) => {
  const coSigner = getSliceWalletSessionCoSigner(session)
  if (coSigner === null) return false
  const identity = resolveSliceWalletSessionIdentity(session)
  if (identity === null) return false
  const { installed } = await getKernelPermissionInstallState({
    account: session.account,
    client,
    cosignedKey: { signerId: identity.signerId, coSigner },
    permission: createPermissionData(session, identity.permissionId)
  })
  return installed
}

/** Check all checkout modules and the exact signer coordinates together at one block. */
export const isSliceWalletCheckoutPermissionInstalled = async ({
  blockNumber,
  client,
  session
}: {
  blockNumber?: bigint
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  session: SliceWalletFrameSession
}) => {
  if (session.grantKind !== "checkout" || session.checkout === undefined)
    throw new Error("Expected a checkout permission.")
  const identity = resolveSliceWalletSessionIdentity(session)
  if (identity === null) return false
  const permission = createPermissionData(session, identity.permissionId)
  const [callPolicy, timestampPolicy, signer] =
    getKernelPermissionInstalls(permission)
  if (
    callPolicy === undefined ||
    timestampPolicy === undefined ||
    signer === undefined
  )
    throw new Error("The checkout permission modules are unavailable.")
  const moduleRead = (install: typeof callPolicy) => ({
    abi: kernelAccountAbi,
    address: session.account,
    args: [install.moduleType, install.module, permission.id] as const,
    functionName: "isModuleInstalled" as const
  })
  const [callInstalled, timestampInstalled, signerInstalled, stored] =
    await getAction(
      client,
      multicall,
      "multicall"
    )({
      allowFailure: false,
      batchSize: 0,
      ...(blockNumber === undefined ? {} : { blockNumber }),
      contracts: [
        moduleRead(callPolicy),
        moduleRead(timestampPolicy),
        moduleRead(signer),
        cosignedSessionConfiguration(
          signer.module,
          permission.id,
          session.account
        )
      ]
    })
  return (
    callInstalled &&
    timestampInstalled &&
    signerInstalled &&
    matchesCosignedSession(
      stored,
      identity.signerId,
      getSliceWalletSessionCoSigner(session) ?? zeroAddress
    )
  )
}
