import {
  type Address,
  concat,
  decodeFunctionData,
  decodeFunctionResult,
  encodeFunctionData,
  erc20Abi,
  erc721Abi,
  type Hex,
  isAddressEqual,
  maxUint160,
  maxUint256,
  multicall3Abi,
  padHex,
  parseAbi,
  toHex,
  zeroAddress
} from "viem"
import type {
  SliceWalletSnapshotMetadata,
  SliceWalletSnapshotValues
} from "./internal/types"
import {
  sliceWalletEntryPoint,
  sliceWalletPermit2Address,
  sliceWalletSimulationCaller,
  sliceWalletSimulationMulticall,
  sliceWalletSimulationStaticCallProxy
} from "./protocol/constants"
import type { SliceWalletProtocolValue } from "./protocol/index"
import {
  getSliceWalletSimulationSnapshotGas,
  sliceWalletSimulationPermit2Abi
} from "./simulationExecution"
import { parseSliceWalletTokenSymbol } from "./tokenMetadata"
import type {
  SliceWalletExactCallSimulation,
  SliceWalletNftTokenApprovalChange,
  SliceWalletSimulationAsset
} from "./types"

type ProtocolRecord = { readonly [key: string]: SliceWalletProtocolValue }

type SnapshotDescriptor =
  | { kind: "decimals"; token: Address }
  | { kind: "entry-point-deposit" }
  | { key: string; kind: "allowance" }
  | { key: string; kind: "nft-token-approval" }
  | { key: string; kind: "permit2-allowance" }
  | { kind: "native-balance" }
  | { kind: "symbol"; token: Address }
  | { kind: "token-balance"; token: Address }

export { parseSliceWalletTokenSymbol as parseSliceWalletSimulationTokenSymbol } from "./tokenMetadata"

type Aggregate3Call = {
  allowFailure: boolean
  callData: Hex
  target: Address
}

export const getSliceWalletSimulationSnapshotPlan = ({
  account,
  approvals,
  includeTokenMetadata = true,
  nftTokenApprovals = new Map(),
  permit2Approvals = new Map(),
  tokenAddresses
}: {
  account: Address
  approvals: ReadonlyMap<string, { spender: Address; token: Address }>
  // Metadata cannot change within one simulation, so the baseline block skips
  // those reads and reuses the after-block's values.
  includeTokenMetadata?: boolean
  nftTokenApprovals?: ReadonlyMap<
    string,
    { collection: Address; tokenId: bigint }
  >
  permit2Approvals?: ReadonlyMap<string, { spender: Address; token: Address }>
  tokenAddresses: readonly Address[]
}) => {
  const descriptors: SnapshotDescriptor[] = [
    { kind: "native-balance" },
    { kind: "entry-point-deposit" },
    ...tokenAddresses.flatMap((token) => [
      { kind: "token-balance" as const, token },
      ...(includeTokenMetadata
        ? [
            { kind: "decimals" as const, token },
            { kind: "symbol" as const, token }
          ]
        : [])
    ]),
    ...[...approvals].map(([key]) => ({ key, kind: "allowance" as const })),
    ...[...permit2Approvals].map(([key]) => ({
      key,
      kind: "permit2-allowance" as const
    })),
    ...[...nftTokenApprovals].map(([key]) => ({
      key,
      kind: "nft-token-approval" as const
    }))
  ]
  // Every read is routed through the injected static-call forwarder so a
  // hostile token cannot mutate state while it is being measured. The
  // forwarder's calldata layout is <32-byte left-padded inner target> ++
  // <original call data>.
  const staticRead = (innerTarget: Address, callData: Hex): Aggregate3Call => ({
    allowFailure: true,
    callData: concat([padHex(innerTarget, { size: 32 }), callData]),
    target: sliceWalletSimulationStaticCallProxy
  })
  const calls = descriptors.map((descriptor): Aggregate3Call => {
    if (descriptor.kind === "native-balance") {
      return {
        allowFailure: false,
        callData: encodeFunctionData({
          abi: multicall3Abi,
          args: [account],
          functionName: "getEthBalance"
        }),
        target: sliceWalletSimulationMulticall
      }
    }
    if (descriptor.kind === "entry-point-deposit") {
      return {
        allowFailure: false,
        callData: encodeFunctionData({
          abi: sliceWalletEntryPoint.abi,
          args: [account],
          functionName: "balanceOf"
        }),
        target: sliceWalletEntryPoint.address
      }
    }
    if (descriptor.kind === "allowance") {
      const approval = approvals.get(descriptor.key)
      if (approval === undefined) {
        throw new Error(
          "Wallet simulation allowance descriptor is unavailable."
        )
      }
      return staticRead(
        approval.token,
        encodeFunctionData({
          abi: erc20Abi,
          args: [account, approval.spender],
          functionName: "allowance"
        })
      )
    }
    if (descriptor.kind === "permit2-allowance") {
      const approval = permit2Approvals.get(descriptor.key)
      if (approval === undefined) {
        throw new Error(
          "Wallet simulation Permit2 allowance descriptor is unavailable."
        )
      }
      return staticRead(
        sliceWalletPermit2Address,
        encodeFunctionData({
          abi: sliceWalletSimulationPermit2Abi,
          args: [account, approval.token, approval.spender],
          functionName: "allowance"
        })
      )
    }
    if (descriptor.kind === "nft-token-approval") {
      const approval = nftTokenApprovals.get(descriptor.key)
      if (approval === undefined) {
        throw new Error(
          "Wallet simulation collectible approval descriptor is unavailable."
        )
      }
      return staticRead(
        approval.collection,
        encodeFunctionData({
          abi: erc721Abi,
          args: [approval.tokenId],
          functionName: "getApproved"
        })
      )
    }
    return staticRead(
      descriptor.token,
      encodeFunctionData({
        abi: erc20Abi,
        functionName:
          descriptor.kind === "token-balance"
            ? "balanceOf"
            : descriptor.kind === "decimals"
              ? "decimals"
              : "symbol",
        ...(descriptor.kind === "token-balance" ? { args: [account] } : {})
      })
    )
  })
  const data = encodeFunctionData({
    abi: multicall3Abi,
    args: [calls],
    functionName: "aggregate3"
  })
  return {
    call: {
      data,
      from: sliceWalletSimulationCaller,
      gas: toHex(getSliceWalletSimulationSnapshotGas(data, calls.length)),
      to: sliceWalletSimulationMulticall
    } satisfies ProtocolRecord,
    parse: (data: Hex): SliceWalletSnapshotValues => {
      const results = decodeFunctionResult({
        abi: multicall3Abi,
        data,
        functionName: "aggregate3"
      })
      if (results.length !== descriptors.length) {
        throw new Error("Wallet simulation snapshot returned an invalid count.")
      }
      const values: SliceWalletSnapshotValues = {
        allowances: new Map(),
        entryPointDeposit: 0n,
        metadata: new Map(
          tokenAddresses.map((address) => [
            address.toLowerCase(),
            { address, decimals: null, symbol: null }
          ])
        ),
        nativeBalance: 0n,
        nftTokenApprovals: new Map(),
        permit2Allowances: new Map(),
        tokenBalances: new Map()
      }
      for (const [index, descriptor] of descriptors.entries()) {
        const result = results[index]
        if (result === undefined) {
          throw new Error("Wallet simulation snapshot result is unavailable.")
        }
        const required =
          descriptor.kind === "native-balance" ||
          descriptor.kind === "entry-point-deposit"
        if (!result.success && required) {
          throw new Error("Wallet simulation snapshot read failed.")
        }
        if (!result.success) continue
        const entry =
          descriptor.kind === "decimals" || descriptor.kind === "symbol"
            ? values.metadata.get(descriptor.token.toLowerCase())
            : undefined
        try {
          if (descriptor.kind === "native-balance") {
            values.nativeBalance = decodeFunctionResult({
              abi: multicall3Abi,
              data: result.returnData,
              functionName: "getEthBalance"
            })
          } else if (descriptor.kind === "entry-point-deposit") {
            values.entryPointDeposit = decodeFunctionResult({
              abi: sliceWalletEntryPoint.abi,
              data: result.returnData,
              functionName: "balanceOf"
            })
          } else if (descriptor.kind === "token-balance") {
            values.tokenBalances.set(
              descriptor.token.toLowerCase(),
              decodeFunctionResult({
                abi: erc20Abi,
                data: result.returnData,
                functionName: "balanceOf"
              })
            )
          } else if (descriptor.kind === "allowance") {
            values.allowances.set(
              descriptor.key,
              decodeFunctionResult({
                abi: erc20Abi,
                data: result.returnData,
                functionName: "allowance"
              })
            )
          } else if (descriptor.kind === "permit2-allowance") {
            const [amount, expiration] = decodeFunctionResult({
              abi: sliceWalletSimulationPermit2Abi,
              data: result.returnData,
              functionName: "allowance"
            })
            values.permit2Allowances.set(descriptor.key, { amount, expiration })
          } else if (descriptor.kind === "nft-token-approval") {
            values.nftTokenApprovals.set(
              descriptor.key,
              decodeFunctionResult({
                abi: erc721Abi,
                data: result.returnData,
                functionName: "getApproved"
              })
            )
          } else if (entry !== undefined) {
            if (descriptor.kind === "decimals") {
              entry.decimals = decodeFunctionResult({
                abi: erc20Abi,
                data: result.returnData,
                functionName: "decimals"
              })
            } else {
              entry.symbol = parseSliceWalletTokenSymbol(
                decodeFunctionResult({
                  abi: erc20Abi,
                  data: result.returnData,
                  functionName: "symbol"
                })
              )
            }
          }
        } catch {
          if (required) {
            throw new Error("Wallet simulation snapshot read failed.")
          }
        }
      }
      return values
    }
  }
}

export const getSliceWalletSimulationErc20Asset = (
  address: Address,
  metadata: ReadonlyMap<string, SliceWalletSnapshotMetadata>
): Extract<SliceWalletSimulationAsset, { type: "erc20" }> => ({
  address,
  decimals: metadata.get(address.toLowerCase())?.decimals ?? null,
  symbol: metadata.get(address.toLowerCase())?.symbol ?? null,
  type: "erc20"
})

type Hints = ReturnType<
  typeof import("./simulationAssets").collectSliceWalletSimulationAssetChanges
>

const approvalKinds = [
  "approvals",
  "permit2Approvals",
  "nftTokenApprovals"
] as const
const grants = (hints: Hints) => ({
  approvals: hints.limits,
  permit2Approvals: hints.permit2Limits,
  nftTokenApprovals: hints.tokenSpenders
})

// Select across all approval kinds before arranging reads in snapshot order.
export const selectSimulationReads = (
  hints: Hints,
  targets: ReadonlySet<string>
) => {
  const granted = grants(hints)
  const approvedTokens = new Set(
    [...hints.limits.keys(), ...hints.permit2Limits.keys()].map((key) =>
      key.slice(0, 42)
    )
  )
  const candidates = ([...approvalKinds, "tokens"] as const).flatMap((kind) =>
    [...hints[kind].keys()].map((key) => {
      const address = key.slice(0, 42)
      const target =
        targets.has(address) ||
        (kind === "permit2Approvals" &&
          targets.has(sliceWalletPermit2Address.toLowerCase()))
      const outgoing =
        kind === "tokens"
          ? hints.outgoingTokens.has(key)
          : granted[kind].has(key)
      const rank = outgoing
        ? 0
        : kind === "tokens" && approvedTokens.has(key)
          ? 1
          : 2
      return { kind, key, rank: rank * 2 + Number(!target) }
    })
  )
  const selected = {
    approvals: new Set<string>(),
    permit2Approvals: new Set<string>(),
    nftTokenApprovals: new Set<string>(),
    tokens: new Set<string>()
  }
  let reads = 0
  let authorities = 0
  for (const { kind, key } of candidates.sort(
    (a, b) =>
      a.rank - b.rank ||
      Number(a.kind === "tokens") - Number(b.kind === "tokens") ||
      a.key.localeCompare(b.key)
  )) {
    if (reads === 64) break
    if (kind !== "tokens") {
      if (authorities === 32) continue
      authorities++
    }
    selected[kind].add(key)
    reads++
  }
  const picked = <T>(map: ReadonlyMap<string, T>, keys: Set<string>) =>
    new Map(
      [...map]
        .filter(([key]) => keys.has(key))
        .sort(([a], [b]) => a.localeCompare(b))
    )
  return {
    approvals: picked(hints.approvals, selected.approvals),
    permit2Approvals: picked(hints.permit2Approvals, selected.permit2Approvals),
    nftTokenApprovals: picked(
      hints.nftTokenApprovals,
      selected.nftTokenApprovals
    ),
    tokenAddresses: [...picked(hints.tokens, selected.tokens).values()]
  }
}

export const omittedSimulationChanges = (
  reads: ReturnType<typeof selectSimulationReads>,
  discovery: Hints,
  replay: Hints,
  mark: (address: Address, kind: "balance" | "allowance") => void
) => {
  const missing = new Set<string>()
  const tracked = new Set(
    reads.tokenAddresses.map((address) => address.toLowerCase())
  )
  for (const hints of [discovery, replay]) {
    for (const [address, kinds] of hints.unread)
      for (const kind of kinds) mark(address, kind)
    for (const [key, token] of hints.tokens)
      if (!tracked.has(key)) mark(token, "balance")
    // Transfers past the trace limit already count. Count each retained
    // recipient whose token missed a snapshot once across both runs.
    for (const { currency, recipient } of hints.outgoingTransfers) {
      const token = currency?.toLowerCase()
      if (
        token &&
        !tracked.has(token) &&
        (hints === replay || !replay.outgoingTokens.has(token))
      )
        missing.add(`${token}:${recipient}`)
    }
    const granted = grants(hints)
    for (const kind of approvalKinds) {
      for (const [key, item] of hints[kind]) {
        if (reads[kind].has(key)) continue
        mark("token" in item ? item.token : item.collection, "allowance")
        if (granted[kind].has(key)) missing.add(`${kind}:${key}`)
      }
    }
  }
  return missing.size + replay.outgoingChangesOmitted
}

const allowanceCalls = parseAbi([
  "function approve(address spender,uint256 amount)",
  "function increaseAllowance(address spender,uint256 amount)",
  "function decreaseAllowance(address spender,uint256 amount)"
])

export const allowanceSettings = (
  calls: SliceWalletExactCallSimulation["calls"],
  hints: Hints
) => {
  const settings = new Map<string, bigint[]>()
  for (const { to, data } of calls) {
    if (!data || !hints.tokens.has(to.toLowerCase())) continue
    try {
      const {
        functionName,
        args: [spender, amount]
      } = decodeFunctionData({ abi: allowanceCalls, data })
      const key = `${to.toLowerCase()}:${spender.toLowerCase()}`
      const amounts = settings.get(key) ?? []
      amounts.push(functionName === "decreaseAllowance" ? 0n : amount)
      settings.set(key, amounts)
    } catch {
      /* Other token calls do not set allowances. */
    }
  }
  return settings
}

// Permit2 only logs settings. ERC-20 can also log a falling balance
// on use. A renewed grant or an explicit later setting distinguishes them.
export const temporaryLimit = (
  logged: readonly bigint[] | undefined,
  final: bigint,
  settings?: readonly bigint[]
) => {
  const permit2 = settings === undefined
  const grants = settings ?? logged ?? []
  let replaced = grants.slice(0, -1).some((amount) => amount > 0n)
  let total = grants.reduce((sum, value) => sum + value, 0n)
  let maximum = 0n
  let previous = 0n
  let inferred = 0n
  let grantCount = 0
  for (const value of logged ?? []) {
    if (value > maximum) maximum = value
    if (value > 0n && value >= previous) {
      if (grantCount > 0) replaced = true
      grantCount++
      inferred += value
    }
    if (value > 0n) previous = value
  }
  if (!replaced) return
  // Direct increases name the increment, while their logs name the new
  // balance. Count the logged grants only when more settings were observed.
  if (
    !permit2 &&
    grantCount > grants.filter((value) => value > 0n).length &&
    inferred > total
  )
    total = inferred
  const cap = permit2 ? maxUint160 : maxUint256
  const peak = total > cap ? cap : total > maximum ? total : maximum
  return peak > final ? peak.toString() : undefined
}

export const reviewTokenApprovals = (
  nftTokenApprovals: Hints["nftTokenApprovals"],
  before: SliceWalletSnapshotValues,
  after: SliceWalletSnapshotValues,
  replayHints: Hints,
  markUnresolved: (address: Address, kind: "allowance") => void
) =>
  [...nftTokenApprovals].flatMap<SliceWalletNftTokenApprovalChange>(
    ([key, approval]) => {
      const simulated = after.nftTokenApprovals.get(key)
      if (simulated === undefined) {
        markUnresolved(approval.collection, "allowance")
        return []
      }
      // A token the calls mint has no approval to read before them.
      const current = before.nftTokenApprovals.get(key) ?? zeroAddress
      const temporarySpenders = replayHints.departed.has(key)
        ? []
        : [...(replayHints.tokenSpenders.get(key) ?? [])].filter(
            (address) =>
              !isAddressEqual(address, simulated) &&
              !isAddressEqual(address, current)
          )
      return !temporarySpenders.length && isAddressEqual(current, simulated)
        ? []
        : [
            {
              ...(temporarySpenders.length ? { temporarySpenders } : {}),
              collection: approval.collection,
              current: isAddressEqual(current, zeroAddress) ? null : current,
              simulated: isAddressEqual(simulated, zeroAddress)
                ? null
                : simulated,
              tokenId: approval.tokenId.toString()
            }
          ]
    }
  )
