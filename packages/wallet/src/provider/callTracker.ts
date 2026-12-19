import {
  type Address,
  bytesToHex,
  encodeEventTopics,
  type Hex,
  numberToHex
} from "viem"
import { sliceWalletEntryPoint } from "../protocol/constants"
import type { WalletCall } from "../protocol/index"
import type { SliceWalletRequestPaymasterService } from "../types/bundler"
import type { StoredWalletCall } from "../types/providerInternal"
import { SliceWalletProviderRpcError } from "./errors"
import {
  readStoredSliceWalletCall,
  writeStoredSliceWalletCall
} from "./storage"

const [operationTopic] = encodeEventTopics({
  abi: sliceWalletEntryPoint.abi,
  eventName: "UserOperationEvent"
})

type OperationLog = {
  address: Address
  data: Hex
  logIndex?: number | null
  topics: readonly Hex[]
}

type UserOperationReceipt = {
  actualGasUsed: bigint
  logs: readonly OperationLog[]
  userOpHash?: Hex
  receipt: {
    blockHash: Hex
    blockNumber: bigint
    logs?: readonly OperationLog[]
    transactionHash: Hex
    transactionIndex?: number
  }
  success: boolean
}

/** Resolve a call already scoped to the requesting site, including a pending receipt. */
export const readSliceWalletCallsStatus = async (
  id: string,
  call: Pick<StoredWalletCall, "chainId" | "userOperationHash"> | null,
  getUserOperationReceipt: (
    hash: Hex,
    chainId: number
  ) => Promise<UserOperationReceipt>
) => {
  if (!call) {
    throw new SliceWalletProviderRpcError(5730, "Unknown wallet call id.")
  }
  try {
    const operation = await getUserOperationReceipt(
      call.userOperationHash,
      call.chainId
    )
    // Bundlers can omit the EntryPoint event from the operation's own logs.
    // Include only this operation's event from the full transaction.
    const isOwnEvent = ({ address, topics }: OperationLog) =>
      address.toLowerCase() === sliceWalletEntryPoint.address.toLowerCase() &&
      topics[0]?.toLowerCase() === operationTopic &&
      topics[1]?.toLowerCase() === call.userOperationHash.toLowerCase()
    const ownEvent = operation.logs.find(isOwnEvent)
    const fullEvent =
      ownEvent?.logIndex == null
        ? operation.receipt.logs?.find(isOwnEvent)
        : undefined
    const logs =
      fullEvent && !ownEvent ? [...operation.logs, fullEvent] : operation.logs
    const { transactionIndex } = operation.receipt
    // Keep minimal calls-status responses unchanged when the bundler gave
    // us neither an operation identity nor a position within the block.
    const hasPosition =
      transactionIndex != null || logs.some((log) => log.logIndex != null)
    return {
      atomic: true,
      ...(operation.userOpHash || ownEvent || fullEvent || hasPosition
        ? { userOperationHash: call.userOperationHash }
        : {}),
      chainId: numberToHex(call.chainId),
      id,
      receipts: [
        {
          blockHash: operation.receipt.blockHash,
          blockNumber: numberToHex(operation.receipt.blockNumber),
          gasUsed: numberToHex(operation.actualGasUsed),
          logs: logs.map((log) => {
            const index =
              log === ownEvent
                ? (log.logIndex ?? fullEvent?.logIndex)
                : log.logIndex
            return {
              address: log.address,
              data: log.data,
              ...(index == null ? {} : { logIndex: numberToHex(index) }),
              topics: [...log.topics]
            }
          }),
          status: operation.success ? "0x1" : "0x0",
          transactionHash: operation.receipt.transactionHash,
          ...(transactionIndex == null
            ? {}
            : { transactionIndex: numberToHex(transactionIndex) })
        }
      ],
      status: operation.success ? 200 : 500,
      version: "2.0.0"
    }
  } catch (error) {
    if (
      error instanceof Error &&
      error.name === "UserOperationReceiptNotFoundError"
    ) {
      return {
        atomic: true,
        chainId: numberToHex(call.chainId),
        id,
        status: 100,
        version: "2.0.0"
      }
    }
    throw error
  }
}

export const createSliceWalletCallTracker = ({
  chainId,
  crypto,
  getUserOperationReceipt,
  sendUserOperation,
  storage
}: {
  chainId: number
  crypto: Crypto
  getUserOperationReceipt: (hash: Hex) => Promise<UserOperationReceipt>
  sendUserOperation: (
    calls: readonly WalletCall[],
    paymasterService?: SliceWalletRequestPaymasterService
  ) => Promise<Hex>
  storage: Storage | null
}) => {
  const memoryCalls = new Map<string, StoredWalletCall>()
  const reservedCallIds = new Set<string>()

  const reserveCallId = (requested?: string) => {
    let id = requested
    if (id === undefined) {
      do {
        const bytes = new Uint8Array(32)
        crypto.getRandomValues(bytes)
        id = bytesToHex(bytes)
      } while (
        reservedCallIds.has(id) ||
        memoryCalls.has(id) ||
        readStoredSliceWalletCall(storage, id) !== null
      )
    }
    if (
      reservedCallIds.has(id) ||
      memoryCalls.has(id) ||
      readStoredSliceWalletCall(storage, id) !== null
    ) {
      throw new SliceWalletProviderRpcError(
        5720,
        "Call id has already been used."
      )
    }
    reservedCallIds.add(id)
    return id
  }

  return {
    hasCall: (id: string) => memoryCalls.has(id),
    getCallsStatus: async (id: string) => {
      const call = memoryCalls.get(id) ?? readStoredSliceWalletCall(storage, id)
      return readSliceWalletCallsStatus(id, call, getUserOperationReceipt)
    },
    sendCalls: async (
      calls: readonly WalletCall[],
      requestedId?: string,
      paymasterService?: SliceWalletRequestPaymasterService
    ) => {
      const id = reserveCallId(requestedId)
      try {
        const userOperationHash = await sendUserOperation(
          calls,
          paymasterService
        )
        const stored = {
          chainId,
          createdAt: Date.now(),
          id,
          userOperationHash
        }
        memoryCalls.set(id, stored)
        writeStoredSliceWalletCall(storage, stored)
        return { id, userOperationHash }
      } finally {
        reservedCallIds.delete(id)
      }
    }
  }
}
