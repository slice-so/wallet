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
export const isSliceBundlerPaymasterRejection = (
  code: number,
  message: string
) => {
  if (code === -32000)
    return /^precheck failed: paymaster deposit is \d+ but must be at least \d+ to pay for this operation$/.test(
      message
    )
  if (!isSliceBundlerAdmissionRejectionCode(code)) return false
  const reason =
    /^(?:UserOperation reverted (?:during simulation )?with reason: |validation reverted: )?(AA\d{2})\b/i.exec(
      message
    )
  if (reason) return /^AA3[0-46]$/i.test(reason[1] ?? "")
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

export const findBundlerRefusal = <Failure>(error: Failure) => {
  let current: Error | null = error instanceof Error ? error : null
  for (let depth = 0; depth < 16; depth++) {
    if (current instanceof RpcRequestError)
      return current.status !== undefined && current.status >= 500
        ? null
        : current
    if (!(current?.cause instanceof Error)) return null
    current = current.cause
  }
  return null
}

export const isPaymasterAdmissionError = <Failure>(error: Failure) => {
  const rpc = findBundlerRefusal(error)
  return rpc !== null && isSliceBundlerPaymasterRejection(rpc.code, rpc.details)
}
