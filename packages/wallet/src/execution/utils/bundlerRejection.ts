import {
  classifyAltoBundlerRetryReason,
  type SliceBundlerRetryReason,
  sliceBundlerRetryDataCode,
  sliceBundlerRetryRpcCode
} from "../../protocol/execution"
import {
  findBundlerRefusal,
  isSliceBundlerAdmissionRejectionCode,
  isSliceBundlerPaymasterRejection
} from "../../protocol/execution/utils/paymasterRejection"

export {
  isPaymasterAdmissionError,
  isSliceBundlerAdmissionRejectionCode,
  isSliceBundlerPaymasterRejection
} from "../../protocol/execution/utils/paymasterRejection"

/** A bundler refused the sender's prefund before it admitted the operation. */
export const isSliceBundlerPrefundRejection = (code: number, message: string) =>
  (isSliceBundlerAdmissionRejectionCode(code) &&
    /^(?:UserOperation reverted (?:during simulation )?with reason: |validation reverted: )?AA21 didn't pay prefund\.?$/i.test(
      message
    )) ||
  (code === -32000 &&
    /^precheck failed: sender balance and deposit together is \d+ but must be at least \d+ to pay for this operation$/.test(
      message
    ))

/** The pinned Slice fee-admission marker the bundler proxy attaches to Alto v2 fee errors. */
export const getSliceBundlerRetryReason = (
  error: unknown
): SliceBundlerRetryReason | null => {
  const rpcError = findBundlerRefusal(error)
  if (rpcError === null || rpcError.code !== sliceBundlerRetryRpcCode) {
    return null
  }
  const data = rpcError.data
  if (typeof data !== "object" || data === null || Array.isArray(data)) {
    return null
  }
  if (
    !("code" in data) ||
    data.code !== sliceBundlerRetryDataCode ||
    !("provider" in data) ||
    data.provider !== "alto-v2" ||
    !("version" in data) ||
    data.version !== "1" ||
    !("reason" in data)
  ) {
    return null
  }
  return data.reason === "fee_floor" ||
    data.reason === "replacement_underpriced"
    ? data.reason
    : null
}

/** Why a signed send was definitely refused. A lost or ambiguous answer stays unknown. */
export const getSliceBundlerAdmissionRejectionReason = (error: unknown) => {
  const rpcError = findBundlerRefusal(error)
  if (rpcError === null) return null
  if (isSliceBundlerPrefundRejection(rpcError.code, rpcError.details))
    return "unfunded" as const
  return isSliceBundlerAdmissionRejectionCode(rpcError.code) ||
    isSliceBundlerPaymasterRejection(rpcError.code, rpcError.details) ||
    getSliceBundlerRetryReason(error) !== null
    ? ("bundler-rejected" as const)
    : null
}

export const isSliceBundlerAdmissionRejection = (error: unknown) =>
  getSliceBundlerAdmissionRejectionReason(error) !== null

/**
 * The bundler refused the operation because another operation at its nonce
 * ran first (ERC-4337 `AA25`). Alto also answers `AA25` for an operation it
 * still holds unmined at that nonce; that nonce isn't used yet.
 */
export const isSliceBundlerNonceUsedRejection = (error: unknown) => {
  const rpcError = findBundlerRefusal(error)
  return (
    rpcError !== null &&
    isSliceBundlerAdmissionRejectionCode(rpcError.code) &&
    !isSliceBundlerPaymasterRejection(rpcError.code, rpcError.details) &&
    /\bAA25\b/.test(rpcError.details) &&
    classifyAltoBundlerRetryReason({
      code: rpcError.code,
      message: rpcError.details
    }) === null
  )
}
