import {
  type Address,
  encodeErrorResult,
  getAddress,
  type Hex,
  isAddress,
  isHex,
  keccak256,
  toHex,
  zeroAddress
} from "viem"
import { getSliceWalletUserOperationDeclaredGasCeiling } from "./executionSafety"
import type {
  SliceWalletSnapshotMetadata,
  SliceWalletSnapshotValues
} from "./internal/types"
import { decodeSliceWalletRootUserOperationCalls } from "./protocol/calls"
import { sliceWalletEntryPoint } from "./protocol/constants"
import type { SliceWalletProtocolValue } from "./protocol/index"
import { SliceWalletPrefundError } from "./protocol/prefundError"
import { isSliceWalletUserOperationSponsored } from "./protocol/sponsorship"
import { collectSliceWalletSimulationAssetChanges } from "./simulationAssets"
import {
  getSliceWalletSimulationBlockGasLimit,
  getSliceWalletSimulationPlan,
  getSliceWalletUserOperationSimulationResult
} from "./simulationExecution"

export {
  getSliceWalletSimulationSignature,
  getSliceWalletSimulationValidatorAddresses,
  isSliceWalletSimulationSignature
} from "./simulationExecution"

import {
  allowanceSettings,
  getSliceWalletSimulationErc20Asset,
  getSliceWalletSimulationSnapshotPlan,
  omittedSimulationChanges,
  reviewTokenApprovals,
  selectSimulationReads,
  temporaryLimit
} from "./simulationSnapshots"
import type {
  SliceWalletAllowanceDelta,
  SliceWalletBalanceDelta,
  SliceWalletExactCallSimulation,
  SliceWalletSimulationAsset,
  SliceWalletUnresolvedAssetChange,
  SliceWalletUnsignedUserOperation
} from "./types"

type ProtocolRecord = { readonly [key: string]: SliceWalletProtocolValue }

type RpcEnvelope =
  | { error: string; status: "error" }
  | { result: SliceWalletProtocolValue; status: "success" }

type SimulatedLog = {
  address: Address
  data: Hex
  topics: readonly Hex[]
}

type SnapshotPlan = ReturnType<typeof getSliceWalletSimulationSnapshotPlan>

const simulationRpcTimeoutMs = 15_000

// EntryPoint's top-level refusal of the one operation in this handleOps call.
const senderPrefundRevert = encodeErrorResult({
  abi: sliceWalletEntryPoint.abi,
  errorName: "FailedOp",
  args: [0n, "AA21 didn't pay prefund"]
})

const record = (
  value: SliceWalletProtocolValue,
  label: string
): ProtocolRecord => {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new Error(`${label} must be an object.`)
  }
  return value as ProtocolRecord
}

const array = (
  value: SliceWalletProtocolValue,
  label: string
): readonly SliceWalletProtocolValue[] => {
  if (!Array.isArray(value)) throw new Error(`${label} must be an array.`)
  return value
}

const quantity = (value: SliceWalletProtocolValue, label: string) => {
  if (
    typeof value !== "string" ||
    !/^0x(?:0|[1-9a-f][0-9a-f]*)$/i.test(value)
  ) {
    throw new Error(`${label} must be a canonical quantity.`)
  }
  return BigInt(value)
}

/** Statuses may use any hex width; accept every encoding of success. */
const succeeded = (value: SliceWalletProtocolValue | undefined) => {
  if (typeof value !== "string" || !isHex(value, { strict: true })) {
    return false
  }
  return BigInt(value) === 1n
}

const rpcEnvelope = (value: SliceWalletProtocolValue): RpcEnvelope => {
  const input = record(value, "Simulation RPC response")
  if ("error" in input) {
    const error = record(input.error, "Simulation RPC error")
    return {
      error:
        typeof error.message === "string"
          ? error.message
          : "The simulation provider did not include an error message.",
      status: "error"
    }
  }
  if (!("result" in input)) {
    throw new Error("The simulation provider omitted the response result.")
  }
  return { result: input.result, status: "success" }
}

const requestSignal = (signal?: AbortSignal) =>
  signal === undefined
    ? AbortSignal.timeout(simulationRpcTimeoutMs)
    : AbortSignal.any([signal, AbortSignal.timeout(simulationRpcTimeoutMs)])

const postRpc = async ({
  body,
  fetchImpl,
  rpcUrl,
  signal
}: {
  body: SliceWalletProtocolValue
  fetchImpl: typeof fetch
  rpcUrl: string
  signal?: AbortSignal
}) => {
  let response: Response
  try {
    response = await fetchImpl(rpcUrl, {
      body: JSON.stringify(body),
      headers: { "content-type": "application/json" },
      method: "POST",
      signal: requestSignal(signal)
    })
  } catch (error) {
    if (error instanceof DOMException && error.name === "TimeoutError") {
      throw new Error(
        "The wallet simulation service took too long to respond. Please retry in a moment."
      )
    }
    if (error instanceof DOMException && error.name === "AbortError") {
      throw new Error("The wallet simulation request was cancelled.")
    }
    throw new Error("The wallet simulation service is unreachable.")
  }
  if (!response.ok) {
    throw new Error(
      `The wallet simulation service is temporarily unavailable (HTTP ${response.status}).`
    )
  }
  let parsed: SliceWalletProtocolValue
  try {
    parsed = (await response.json()) as SliceWalletProtocolValue
  } catch {
    // Covers truncated streams, timeouts after headers, and malformed JSON.
    throw new Error(
      "The wallet simulation service returned an invalid response."
    )
  }
  return parsed
}

const fetchHeadBlock = async ({
  fetchImpl,
  rpcUrl,
  signal
}: {
  fetchImpl: typeof fetch
  rpcUrl: string
  signal?: AbortSignal
}) => {
  const response = rpcEnvelope(
    await postRpc({
      body: {
        id: 1,
        jsonrpc: "2.0",
        method: "eth_getBlockByNumber",
        params: ["latest", false]
      },
      fetchImpl,
      rpcUrl,
      signal
    })
  )
  if (response.status === "error") {
    throw new Error(
      `The simulation provider rejected the head-block request: ${response.error}`
    )
  }
  const block = record(response.result, "Chain head block")
  const number = quantity(block.number ?? null, "Chain head")
  // With validation disabled, eth_simulateV1 prices gas at a zero base fee
  // unless one is pinned. Every supported chain is EIP-1559, so a head block
  // without a usable base fee must fail the simulation rather than silently
  // understate the EntryPoint's min(maxFee, maxPriority + basefee) charge.
  const rawBaseFeePerGas = block.baseFeePerGas
  if (
    typeof rawBaseFeePerGas !== "string" ||
    !/^0x(?:0|[1-9a-f][0-9a-f]*)$/i.test(rawBaseFeePerGas)
  ) {
    throw new Error(
      "The simulation provider did not report a base fee for the head block."
    )
  }
  return { baseFeePerGas: BigInt(rawBaseFeePerGas), number }
}

const parseLog = (value: SliceWalletProtocolValue): SimulatedLog | null => {
  const input = record(value, "Simulation log")
  if (typeof input.address !== "string" || !isAddress(input.address)) {
    return null
  }
  if (!Array.isArray(input.topics)) return null
  const topics: Hex[] = []
  for (const topic of input.topics) {
    if (typeof topic !== "string" || !isHex(topic, { strict: true })) {
      return null
    }
    topics.push(topic)
  }
  if (typeof input.data !== "string" || !isHex(input.data, { strict: true })) {
    return null
  }
  return {
    address: getAddress(input.address),
    data: input.data,
    topics
  }
}

const readResultCall = (
  results: readonly SliceWalletProtocolValue[],
  index: number,
  label: string
): Hex => {
  const result = record(results[index] ?? null, label)
  if (!succeeded(result.status)) {
    throw new Error(`${label} reverted.`)
  }
  if (
    typeof result.returnData !== "string" ||
    !isHex(result.returnData, { strict: true })
  ) {
    throw new Error(`${label} returned invalid data.`)
  }
  return result.returnData
}

const runSimulation = async ({
  baseFeePerGas,
  baseline,
  blockTag,
  fetchImpl,
  permissionPolicyCount,
  rpcUrl,
  signal,
  snapshot,
  userOperation,
  userOperationSignature
}: {
  baseFeePerGas: bigint
  baseline?: Pick<SnapshotPlan, "call" | "parse">
  blockTag: Hex
  fetchImpl: typeof fetch
  permissionPolicyCount?: number
  rpcUrl: string
  signal?: AbortSignal
  snapshot?: Pick<SnapshotPlan, "call" | "parse">
  userOperation: SliceWalletUnsignedUserOperation
  userOperationSignature?: Hex
}) => {
  const plan = getSliceWalletSimulationPlan(userOperation, {
    permissionPolicyCount,
    ...(userOperationSignature === undefined ? {} : { userOperationSignature })
  })
  const { transactions } = plan
  const calls = transactions.map(({ call }) => call)
  // All calls execute sequentially inside ONE simulated block: they share the
  // same block number, timestamp, and base fee, and later calls observe
  // earlier calls' state changes. Splitting them across blockStateCalls
  // entries would advance the chain between reads and execution.
  const blockCalls = [
    ...(baseline === undefined ? [] : [baseline.call]),
    ...calls,
    ...(snapshot === undefined ? [] : [snapshot.call])
  ]
  const expectedCalls = blockCalls.length
  const response = rpcEnvelope(
    await postRpc({
      body: {
        id: 1,
        jsonrpc: "2.0",
        method: "eth_simulateV1",
        params: [
          {
            blockStateCalls: [
              {
                calls: blockCalls,
                blockOverrides: {
                  // Keeps the EntryPoint's gas charge realistic under
                  // validation:false, which otherwise prices at zero.
                  baseFeePerGas: toHex(baseFeePerGas),
                  // Room for every call's gas, whatever the chain's blocks
                  // hold: a local fork's 40M refuses the 50M execution call.
                  gasLimit: toHex(
                    getSliceWalletSimulationBlockGasLimit(blockCalls)
                  )
                },
                ...("stateOverrides" in plan
                  ? { stateOverrides: plan.stateOverrides }
                  : {})
              }
            ],
            traceTransfers: true,
            validation: false
          },
          blockTag
        ]
      },
      fetchImpl,
      rpcUrl,
      signal
    })
  )
  if (response.status === "error") {
    throw new Error(`Exact wallet call simulation failed: ${response.error}`)
  }
  const blocks = array(response.result, "Simulation result")
  if (blocks.length !== 1) {
    throw new Error(
      "Exact wallet call simulation returned an invalid block count."
    )
  }
  const simulatedBlock = record(blocks[0] ?? null, "Simulated block")
  const results = array(simulatedBlock.calls ?? null, "Simulated calls")
  if (results.length !== expectedCalls) {
    throw new Error(
      "Exact wallet call simulation returned an invalid call count."
    )
  }
  let offset = 0
  const baselineValues: SliceWalletSnapshotValues | undefined =
    baseline === undefined
      ? undefined
      : baseline.parse(readResultCall(results, offset, "Wallet state baseline"))
  if (baseline !== undefined) offset += 1
  const executionStartIndex = offset
  offset += calls.length
  const snapshotValues: SliceWalletSnapshotValues | null =
    snapshot === undefined
      ? null
      : snapshot.parse(
          readResultCall(results, offset, "Wallet simulation snapshot")
        )

  const blockNumber = quantity(
    simulatedBlock.number ?? null,
    "Simulated block number"
  )
  if (blockNumber === 0n) {
    throw new Error(
      "Exact wallet call simulation returned an invalid block number."
    )
  }
  const logs: SimulatedLog[] = []
  for (const [index, value] of results
    .slice(executionStartIndex, executionStartIndex + calls.length)
    .entries()) {
    const result = record(value, "Simulated call")
    const transaction = transactions[index]
    if (transaction === undefined) {
      throw new Error("Exact wallet call simulation result is unavailable.")
    }
    const totalGasUsed = quantity(result.gasUsed ?? null, "Simulated call gas")
    if (!succeeded(result.status)) {
      const returnData =
        typeof result.returnData === "string" &&
        isHex(result.returnData, { strict: true })
          ? result.returnData
          : null
      if (
        !isSliceWalletUserOperationSponsored(userOperation) &&
        returnData?.toLowerCase() === senderPrefundRevert
      ) {
        throw new SliceWalletPrefundError()
      }
      if (
        (returnData === null || returnData === "0x") &&
        totalGasUsed >= transaction.executionGas + transaction.intrinsicGas
      ) {
        throw new Error(
          `Exact wallet call simulation ran out of gas during the ${transaction.label}.`
        )
      }
      const errorValue = result.error
      const error =
        typeof errorValue === "object" &&
        errorValue !== null &&
        !Array.isArray(errorValue)
          ? (errorValue as ProtocolRecord)
          : null
      const message =
        error !== null && typeof error.message === "string"
          ? `: ${error.message}`
          : ""
      const data =
        returnData !== null && returnData !== "0x"
          ? ` (${returnData.slice(0, 130)})`
          : ""
      throw new Error(
        `Exact wallet call simulation reverted during the ${transaction.label}${message}${data}.`
      )
    }
    if (totalGasUsed < transaction.intrinsicGas) {
      throw new Error(
        "Exact wallet call simulation returned invalid gas usage."
      )
    }
    for (const log of array(result.logs ?? null, "Simulated call logs")) {
      const parsed = parseLog(log)
      if (parsed !== null) logs.push(parsed)
    }
  }
  const outcome = getSliceWalletUserOperationSimulationResult(
    logs,
    userOperation.sender
  )
  if (outcome === null) {
    throw new Error(
      "Exact wallet call simulation omitted the UserOperation result."
    )
  }
  if (!outcome.success) {
    throw new Error(
      "Exact wallet call simulation reverted during wallet execution."
    )
  }
  return {
    baselineValues,
    blockNumber,
    gasCost: outcome.gasCost,
    gasUsed: outcome.gasUsed,
    logs,
    snapshotValues
  }
}

/**
 * Replays the exact account calldata that the EntryPoint will execute and
 * discovers affected assets from the simulated logs, then derives exact
 * native/ERC-20 balance, ERC-20 and Permit2 allowance and single ERC-721
 * approval deltas from before/after state snapshots taken inside one atomic
 * pinned-height simulation, and decodes standard ERC-721/ERC-1155 transfer
 * and operator-approval logs. Wrapped ETH's deposits and withdrawals count
 * as its balance changes. Raw amounts remain base-unit decimal strings.
 */
export const simulateSliceWalletRootUserOperation = async ({
  fetch: fetchImpl = fetch,
  permissionPolicyCount,
  rpcUrl,
  signal,
  userOperation,
  userOperationSignature
}: {
  fetch?: typeof fetch
  permissionPolicyCount?: number
  rpcUrl: string
  signal?: AbortSignal
  userOperation: SliceWalletUnsignedUserOperation
  userOperationSignature?: Hex
}): Promise<SliceWalletExactCallSimulation> => {
  const calls = decodeSliceWalletRootUserOperationCalls({
    account: userOperation.sender,
    callData: userOperation.callData
  })
  // Pin every simulation to one explicit height and base fee so asset hints
  // and measured deltas always describe the same state even while the chain
  // advances.
  const head = await fetchHeadBlock({ fetchImpl, rpcUrl, signal })
  const blockTag = toHex(head.number)
  const discovery = await runSimulation({
    baseFeePerGas: head.baseFeePerGas,
    blockTag,
    fetchImpl,
    permissionPolicyCount,
    rpcUrl,
    signal,
    userOperation,
    ...(userOperationSignature === undefined ? {} : { userOperationSignature })
  })
  const targets = new Set(calls.map((call) => call.to.toLowerCase()))
  const hints = collectSliceWalletSimulationAssetChanges(
    discovery.logs,
    userOperation.sender,
    targets
  )
  const unresolvedAssetChanges = new Map<
    string,
    SliceWalletUnresolvedAssetChange
  >()
  const markUnresolved = (
    address: Address,
    kind: SliceWalletUnresolvedAssetChange["kind"]
  ) => {
    unresolvedAssetChanges.set(`${address.toLowerCase()}:${kind}`, {
      address,
      kind
    })
  }
  const reads = selectSimulationReads(hints, targets)
  const { approvals, permit2Approvals, nftTokenApprovals, tokenAddresses } =
    reads
  // Both plans share the same leading descriptor order, so balances and
  // allowances diff by position; only the after-plan carries token metadata,
  // which cannot change within one simulation.
  const snapshotPlanArgs = {
    account: userOperation.sender,
    approvals,
    nftTokenApprovals,
    permit2Approvals,
    tokenAddresses
  } as const
  const replay = await runSimulation({
    baseFeePerGas: head.baseFeePerGas,
    baseline: getSliceWalletSimulationSnapshotPlan({
      ...snapshotPlanArgs,
      includeTokenMetadata: false
    }),
    blockTag,
    fetchImpl,
    permissionPolicyCount,
    rpcUrl,
    signal,
    snapshot: getSliceWalletSimulationSnapshotPlan(snapshotPlanArgs),
    userOperation,
    ...(userOperationSignature === undefined ? {} : { userOperationSignature })
  })
  // Providers may report the first simulated block as the tagged number or its
  // successor; either way the shared base state is the tagged height.
  if (
    replay.blockNumber !== head.number &&
    replay.blockNumber !== head.number + 1n
  ) {
    throw new Error(
      "Wallet simulation provider returned unsupported block numbering."
    )
  }
  const before = replay.baselineValues
  const after = replay.snapshotValues
  if (before === undefined || after === null) {
    throw new Error("Wallet simulation snapshot data is unavailable.")
  }
  // The replay re-derives asset activity at the pinned height; activity
  // beyond the discovery hints cannot be measured and must be disclosed.
  const replayHints = collectSliceWalletSimulationAssetChanges(
    replay.logs,
    userOperation.sender,
    targets
  )
  const outgoingChangesOmitted = omittedSimulationChanges(
    reads,
    hints,
    replayHints,
    markUnresolved
  )
  const metadata: ReadonlyMap<string, SliceWalletSnapshotMetadata> =
    after.metadata
  const walletBalanceDelta = after.nativeBalance - before.nativeBalance
  const entryPointDepositDelta =
    after.entryPointDeposit - before.entryPointDeposit
  const sponsored = isSliceWalletUserOperationSponsored(userOperation)
  const walletGasCost = sponsored ? 0n : replay.gasCost
  // handleOps may move prefund from the wallet into its EntryPoint deposit.
  // Recombine both balances and add paid gas to isolate execution value only.
  const nativeExecutionDelta =
    walletBalanceDelta + entryPointDepositDelta + walletGasCost
  const balanceDeltas: SliceWalletBalanceDelta[] = []
  if (nativeExecutionDelta !== 0n) {
    balanceDeltas.push({
      amount: nativeExecutionDelta.toString(),
      asset: { decimals: 18, symbol: "ETH", type: "native" }
    })
  }
  for (const token of tokenAddresses) {
    const current = before.tokenBalances.get(token.toLowerCase())
    const simulated = after.tokenBalances.get(token.toLowerCase())
    if (current === undefined || simulated === undefined) {
      markUnresolved(token, "balance")
      continue
    }
    const amount = simulated - current
    // A round trip still needs the measured token decimals and symbol.
    if (amount === 0n && !replayHints.outgoingTokens.has(token.toLowerCase()))
      continue
    balanceDeltas.push({
      amount: amount.toString(),
      asset: getSliceWalletSimulationErc20Asset(token, metadata)
    })
  }
  const permit2AllowanceDeltas = [
    ...permit2Approvals
  ].flatMap<SliceWalletAllowanceDelta>(([key, approval]) => {
    const current = before.permit2Allowances.get(key)
    const simulated = after.permit2Allowances.get(key)
    if (current === undefined || simulated === undefined) {
      markUnresolved(approval.token, "allowance")
      return []
    }
    // A new end is a change too: the same amount for longer, or again once
    // the old one expired.
    const peak = temporaryLimit(
      replayHints.permit2Limits.get(key),
      simulated.amount
    )
    return peak === undefined &&
      current.amount === simulated.amount &&
      current.expiration === simulated.expiration
      ? []
      : [
          {
            ...(peak ? { peak } : {}),
            amount: (simulated.amount - current.amount).toString(),
            asset: getSliceWalletSimulationErc20Asset(approval.token, metadata),
            current: current.amount.toString(),
            permit2: {
              currentExpiration: current.expiration.toString(),
              simulatedExpiration: simulated.expiration.toString()
            },
            simulated: simulated.amount.toString(),
            spender: approval.spender
          }
        ]
  })
  const nftTokenApprovalChanges = reviewTokenApprovals(
    nftTokenApprovals,
    before,
    after,
    replayHints,
    markUnresolved
  )
  const settings = allowanceSettings(calls, replayHints)
  const allowanceDeltas: SliceWalletAllowanceDelta[] = [...approvals]
    .sort(([left], [right]) => left.localeCompare(right))
    .flatMap(([key, approval]) => {
      const current = before.allowances.get(key)
      const simulated = after.allowances.get(key)
      if (current === undefined || simulated === undefined) {
        markUnresolved(approval.token, "allowance")
        return []
      }
      const amount = simulated - current
      const peak = temporaryLimit(
        replayHints.limits.get(key),
        simulated,
        settings.get(key) ?? []
      )
      return !peak && amount === 0n
        ? []
        : [
            {
              ...(peak ? { peak } : {}),
              amount: amount.toString(),
              asset: getSliceWalletSimulationErc20Asset(
                approval.token,
                metadata
              ),
              current: current.toString(),
              simulated: simulated.toString(),
              spender: approval.spender
            }
          ]
    })
    .concat(permit2AllowanceDeltas)
  // actualGasUsed spans the whole operation lifecycle, so the comparison must
  // include the paymaster phases for sponsored operations.
  const declaredGasCeiling =
    getSliceWalletUserOperationDeclaredGasCeiling(userOperation)
  return {
    account: userOperation.sender,
    allowanceDeltas,
    balanceDeltas,
    blockNumber: head.number.toString(),
    callDataHash: keccak256(userOperation.callData),
    calls,
    gasBudgetShortfall:
      replay.gasUsed > declaredGasCeiling
        ? {
            declaredGasCeiling: declaredGasCeiling.toString(),
            simulatedGasUsed: replay.gasUsed.toString()
          }
        : null,
    gasUsed: replay.gasUsed.toString(),
    nativeAccounting: {
      actualGasCost: replay.gasCost.toString(),
      entryPointDepositAfter: after.entryPointDeposit.toString(),
      entryPointDepositBefore: before.entryPointDeposit.toString(),
      gasPayer: sponsored ? "paymaster" : "wallet",
      walletBalanceAfter: after.nativeBalance.toString(),
      walletBalanceBefore: before.nativeBalance.toString()
    },
    ...(outgoingChangesOmitted ? { outgoingChangesOmitted } : {}),
    ...(replayHints.nftApprovalsOmitted
      ? { nftApprovalsOmitted: replayHints.nftApprovalsOmitted }
      : {}),
    nftApprovals: [...replayHints.nftApprovals]
      .map(([key, item]) =>
        !item.approved && replayHints.grantedOperators.has(key)
          ? { ...item, grantedThenRevoked: true as const }
          : item
      )
      .sort(
        (left, right) =>
          left.collection
            .toLowerCase()
            .localeCompare(right.collection.toLowerCase()) ||
          left.operator
            .toLowerCase()
            .localeCompare(right.operator.toLowerCase())
      ),
    nftTokenApprovals: nftTokenApprovalChanges,
    nftTransfers: replayHints.nftTransfers,
    nftTransfersOmitted: replayHints.nftTransfersOmitted,
    outgoingTransfers: replayHints.outgoingTransfers.map(
      ({ amount, currency, recipient }) => ({
        amount: amount.toString(),
        asset:
          currency === null
            ? ({ type: "native" } as const)
            : ({ address: currency, type: "erc20" } as const),
        recipient
      })
    ),
    outgoingTransfersOmitted: replayHints.outgoingTransfersOmitted,
    unresolvedAssetChanges: [...unresolvedAssetChanges.values()].sort(
      (left, right) =>
        left.address.toLowerCase().localeCompare(right.address.toLowerCase()) ||
        left.kind.localeCompare(right.kind)
    )
  }
}

/** Gross sends by recipient where the execution also credits the same asset. */
export const getSliceWalletReturnedAssets = (
  simulation: SliceWalletExactCallSimulation,
  shown: readonly { currency: Address; raw: bigint }[] = []
) => {
  const key = (
    asset: SliceWalletExactCallSimulation["outgoingTransfers"][number]["asset"]
  ) => (asset.type === "native" ? "native" : asset.address.toLowerCase())
  const balances = new Map(
    simulation.balanceDeltas.map((delta) => [key(delta.asset), delta])
  )
  const sent = new Map<
    string,
    {
      asset: SliceWalletSimulationAsset
      transfers: Array<{ amount: bigint; recipient: Address }>
      total: bigint
    }
  >()
  for (const { asset, amount, recipient } of simulation.outgoingTransfers) {
    const id = key(asset)
    let group = sent.get(id)
    if (!group) {
      const measured = balances.get(id)?.asset
      if (!measured && asset.type !== "native") continue
      group = {
        asset: measured ?? { type: "native", decimals: 18, symbol: "ETH" },
        transfers: [],
        total: 0n
      }
      sent.set(id, group)
    }
    group.transfers.push({ amount: BigInt(amount), recipient })
    group.total += BigInt(amount)
  }
  return [...sent].flatMap(([id, { asset, transfers, total }]) => {
    if (
      shown.some(
        ({ currency, raw }) =>
          raw === total &&
          currency.toLowerCase() === (id === "native" ? zeroAddress : id)
      )
    )
      return []
    const received = total + BigInt(balances.get(id)?.amount ?? 0)
    return received > 0n ? [{ asset, transfers, received }] : []
  })
}
