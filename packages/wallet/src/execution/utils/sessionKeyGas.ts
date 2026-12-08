import { hexToBigInt, isHex, type Transport, toHex } from "viem"
import { sliceWalletLeanSphincsVerifiers } from "../../protocol/leanSphincs"
import {
  getSliceWalletAppGrantStubSignature,
  getSliceWalletAppGrantVerificationGas,
  getSliceWalletCosignedSessionStubSignature,
  getSliceWalletCosignedSessionVerificationGas
} from "../../protocol/sessionKey"

// Each key's stub under each verifier Slice knows, and the gas of the check it skips.
const stubs = sliceWalletLeanSphincsVerifiers.flatMap((verifier) =>
  [
    {
      gas: getSliceWalletCosignedSessionVerificationGas(verifier),
      stub: getSliceWalletCosignedSessionStubSignature(verifier)
    },
    {
      gas: getSliceWalletAppGrantVerificationGas(verifier),
      stub: getSliceWalletAppGrantStubSignature(verifier)
    }
  ].map(({ gas, stub }) => ({ gas, stub: stub.slice(2).toLowerCase() }))
)

/**
 * A bundler transport whose gas estimate for a co-signed or app grant key's
 * operation covers its leanSPHINCS check: the estimate runs with the key's
 * stub, which stops before the verifier its signer names
 * (`getSliceWalletCosignedSessionStubSignature`,
 * `getSliceWalletAppGrantStubSignature`), so that verifier's check is added
 * to its verification gas.
 */
export const withSliceWalletSessionKeyGas =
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
      const signature =
        typeof operation === "object" &&
        operation !== null &&
        "signature" in operation &&
        typeof operation.signature === "string"
          ? operation.signature.toLowerCase()
          : undefined
      const skipped =
        signature === undefined
          ? undefined
          : stubs.find(({ stub }) => signature.includes(stub))
      if (
        skipped === undefined ||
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
          hexToBigInt(result.verificationGasLimit) + skipped.gas
        )
      }
    }) as typeof inner.request
    return { ...inner, request }
  }
