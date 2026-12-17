import { RpcRequestError } from "viem"

/** ERC-7769 admission errors: the bundler refused the operation before admitting it. */
const bundlerAdmissionRejectionCodes = new Set([
  -32602, -32500, -32501, -32502, -32503, -32504, -32505, -32507, -32508
])

/** Whether a JSON-RPC error code is an ERC-7769 admission refusal. */
export const isSliceBundlerAdmissionRejectionCode = (
  code: number | undefined
) => code !== undefined && bundlerAdmissionRejectionCodes.has(code)

/** Alto and Rundler wrap the EntryPoint reason. Never match an inner revert. */
const readEntryPointReason = (message: string) =>
  /^(?:UserOperation reverted (?:during simulation )?with reason: |validation reverted: )?(AA\d{2})\b/i
    .exec(message)?.[1]
    ?.toUpperCase()

/**
 * Whether a bundler refused an operation because its paymaster's EntryPoint
 * deposit doesn't cover it: Rundler's precheck, or EntryPoint's AA31.
 */
export const isSliceBundlerPaymasterDepositRejection = (
  code: number,
  message: string
) =>
  code === -32000
    ? /^precheck failed: paymaster deposit is \d+ but must be at least \d+ to pay for this operation$/.test(
        message
      )
    : isSliceBundlerAdmissionRejectionCode(code) &&
      readEntryPointReason(message) === "AA31"

export const isSliceBundlerPaymasterRejection = (
  code: number,
  message: string
) => {
  if (isSliceBundlerPaymasterDepositRejection(code, message)) return true
  if (!isSliceBundlerAdmissionRejectionCode(code)) return false
  const reason = readEntryPointReason(message)
  if (reason !== undefined) return /^AA3[0-46]$/.test(reason)
  // Both providers also use reputation errors for other entities, and
  // Rundler uses the same code when its simulation capacity is exhausted.
  if (code === -32504)
    return /^paymaster 0x[a-f0-9]{40} (?:throttled or banned|is banned from using the pimlico|is throttled by the pimlico)$/i.test(
      message
    )
  if (code === -32507)
    return /^(?:Invalid paymaster signature|Invalid UserOp paymasterData)$/.test(
      message
    )
  return code === -32508 || code === -32501
}

/** The JSON-RPC error a bundler answered, along an error's causes. */
export const findBundlerRpcError = <Failure>(error: Failure) => {
  let current: Error | null = error instanceof Error ? error : null
  for (let depth = 0; depth < 16; depth++) {
    if (current instanceof RpcRequestError) return current
    if (!(current?.cause instanceof Error)) return null
    current = current.cause
  }
  return null
}

/** A server error leaves open whether the bundler took the operation. */
export const findBundlerRefusal = <Failure>(error: Failure) => {
  const rpcError = findBundlerRpcError(error)
  return rpcError?.status !== undefined && rpcError.status >= 500
    ? null
    : rpcError
}

/** Whether a bundler refused an operation because of its paymaster. */
export const isPaymasterAdmissionError = <Failure>(error: Failure) => {
  const rpc = findBundlerRefusal(error)
  return rpc !== null && isSliceBundlerPaymasterRejection(rpc.code, rpc.details)
}
