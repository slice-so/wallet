import type { Address, Client, Hex } from "viem"
import { entryPoint09Abi } from "viem/account-abstraction"
import { getBlock, getContractEvents, readContract } from "viem/actions"
import { sliceWalletEntryPoint } from "../../protocol/constants"

/** How long after a block the bundler is taken to report its receipts. */
export const sliceUserOperationReceiptVisibilityMs = 30_000

/** Reads spent looking for that block before the operation is left pending. */
const settledBlockSearchReads = 4

/**
 * A block whose timestamp is at least `sliceUserOperationReceiptVisibilityMs`
 * behind `head`'s, close to that age. The chain's block time only sets the
 * first guess, so a wrong or changed one costs a read, never a block too new.
 * Null when the chain is younger than that or the search runs out of reads.
 */
const getSettledBlock = async (
  client: Client,
  head: { number: bigint; timestamp: bigint }
) => {
  const window = BigInt(
    Math.ceil(sliceUserOperationReceiptVisibilityMs / 1_000)
  )
  const cutoff = head.timestamp - window
  let lag = BigInt(
    Math.ceil(
      sliceUserOperationReceiptVisibilityMs /
        (client.chain?.blockTime ?? 12_000)
    )
  )
  for (let read = 0; read < settledBlockSearchReads; read += 1) {
    if (head.number < lag) return null
    const block = await getBlock(client, { blockNumber: head.number - lag })
    if (block.timestamp <= cutoff) return block
    // Too new: scale the distance by how much of the window it covered.
    const elapsed = head.timestamp - block.timestamp
    lag = elapsed > 0n ? (lag * window + elapsed - 1n) / elapsed : lag * window
  }
  return null
}

// Ten receipt windows cover roughly five minutes even on fast chains.
const readSettledEvents = (
  client: Client,
  sender: Address,
  head: bigint,
  settled: bigint,
  hashes?: readonly Hex[]
) => {
  const span = 10n * (head - settled)
  const blocks = span < 128n ? 128n : span > 2000n ? 2000n : span
  return getContractEvents(client, {
    abi: entryPoint09Abi,
    address: sliceWalletEntryPoint.address,
    args: { sender, ...(hashes ? { userOpHash: [...hashes] } : {}) },
    eventName: "UserOperationEvent",
    fromBlock: settled >= blocks ? settled - blocks + 1n : 0n,
    toBlock: settled,
    strict: true
  })
}

/** A recent settled operation at this nonce. An absent log proves nothing. */
export const readSettledOperationHash = async (
  client: Client,
  { sender, nonce }: { sender: Address; nonce: bigint }
) => {
  const head = await getBlock(client, { blockTag: "latest" })
  const settled = await getSettledBlock(client, head)
  if (settled === null) return null
  const logs = await readSettledEvents(
    client,
    sender,
    head.number,
    settled.number
  )
  return logs.find((log) => log.args.nonce === nonce)?.args.userOpHash ?? null
}

/**
 * Whether an operation can no longer be included: the EntryPoint consumed its
 * nonce's sequence, or its signed validity had ended. Judged from one client
 * at one block, at least `sliceUserOperationReceiptVisibilityMs` behind the
 * latest. With `hashes`, an EntryPoint event for any of them in the recent
 * range keeps the answer false. With `onUnknown`, a used nonce without a
 * recent event is reported separately. If either log read fails, the nonce
 * or signed validity still decides.
 */
export const isSliceUserOperationUnincludable = async ({
  client,
  hashes,
  onIncluded,
  onUnknown,
  operation
}: {
  client: Client
  hashes?: readonly Hex[]
  /** Report a held operation seen at EntryPoint even while its receipt is missing. */
  onIncluded?: () => void
  onUnknown?: () => void
  operation: { nonce: bigint; sender: Address; validUntil?: number }
}) => {
  const head = await getBlock(client, { blockTag: "latest" })
  const settled = await getSettledBlock(client, head)
  if (settled === null) return false
  const expired =
    operation.validUntil !== undefined &&
    settled.timestamp > BigInt(operation.validUntil)
  if (!expired || (hashes?.length && onUnknown)) {
    const settledNonce = await readContract(client, {
      abi: entryPoint09Abi,
      address: sliceWalletEntryPoint.address,
      args: [operation.sender, operation.nonce >> 64n],
      blockNumber: settled.number,
      functionName: "getNonce"
    })
    if (settledNonce <= operation.nonce) return expired
  }
  if (!hashes?.length) return true
  const events = (filter?: readonly Hex[]) =>
    readSettledEvents(
      client,
      operation.sender,
      head.number,
      settled.number,
      filter
    ).catch(() => null)
  const held = (hash: Hex) =>
    hashes.some((candidate) => candidate.toLowerCase() === hash.toLowerCase())
  const logs = await events(hashes)
  if (logs === null) return true
  if (logs.some(({ args }) => held(args.userOpHash))) {
    onIncluded?.()
    return false
  }
  if (onUnknown) {
    const recent = await events()
    if (recent === null) return true
    const used = recent.find(({ args }) => args.nonce === operation.nonce)
    if (!used) onUnknown()
    else if (held(used.args.userOpHash)) {
      onIncluded?.()
      return false
    }
  }
  return true
}

/**
 * What became of the operations signed at one nonce: the receipt of the one
 * that ran, `dropped` once a settled block proves none ran and none can
 * (`isUnincludable`), or `pending`. A refusal or a missing receipt alone
 * settles nothing: receipts are read again after the proof, so an inclusion
 * its block already holds is never mistaken for a drop, and without the
 * chain's answer the operations stay pending.
 */
export const resolveSliceUserOperations = async <Receipt>({
  hashes,
  isUnincludable,
  readReceipt
}: {
  hashes: readonly Hex[]
  isUnincludable: (onIncluded: () => void) => Promise<boolean>
  /** Null while the operation has no receipt. */
  readReceipt: (hash: Hex) => Promise<Receipt | null>
}) => {
  const readIncluded = async () => {
    for (const userOperationHash of hashes) {
      const receipt = await readReceipt(userOperationHash)
      if (receipt !== null)
        return { status: "included" as const, receipt, userOperationHash }
    }
    return null
  }
  const included = await readIncluded()
  if (included !== null) return included
  let ran = false
  const unincludable = await isUnincludable(() => {
    ran = true
  }).catch(() => false)
  if (!unincludable && !ran) return { status: "pending" as const }
  const receipt = await readIncluded()
  if (receipt !== null) return receipt
  if (!ran) return { status: "dropped" as const }
  return {
    status: "pending" as const,
    /** EntryPoint recorded a held operation. Only its receipt is pending. */
    ran: true as const
  }
}
