import { hexToBigInt, isHex, type Transport, toHex } from "viem"
import {
  sliceWalletCosignedSessionStubSignature,
  sliceWalletCosignedSessionVerificationGas
} from "../../protocol/sessionKey"

const stub = sliceWalletCosignedSessionStubSignature.slice(2).toLowerCase()

/**
 * A bundler transport whose gas estimate for a co-signed key's operation
 * covers its leanSPHINCS check: the estimate runs with the key's stub, which
 * stops before the verifier (`sliceWalletCosignedSessionStubSignature`), so
 * the check's gas is added to its verification gas.
 */
export const withSliceWalletCosignedSessionGas =
  (transport: Transport): Transport =>
  (options) => {
    const inner = transport(options)
    const request = (async (
      args: Parameters<typeof inner.request>[0],
      requestOptions?: Parameters<typeof inner.request>[1]
    ) => {
      const result = await inner.request(args, requestOptions)
      if (args.method !== "eth_estimateUserOperationGas") return result
      const [operation] = Array.isArray(args.params) ? args.params : []
      if (
        typeof operation !== "object" ||
        operation === null ||
        !("signature" in operation) ||
        typeof operation.signature !== "string" ||
        !operation.signature.toLowerCase().includes(stub) ||
        typeof result !== "object" ||
        result === null ||
        !("verificationGasLimit" in result) ||
        typeof result.verificationGasLimit !== "string" ||
        !isHex(result.verificationGasLimit)
      )
        return result
      return {
        ...result,
        verificationGasLimit: toHex(
          hexToBigInt(result.verificationGasLimit) +
            sliceWalletCosignedSessionVerificationGas
        )
      }
    }) as typeof inner.request
    return { ...inner, request }
  }
