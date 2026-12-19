import P256KeyVerifier.Assumptions

/-!
# The gas that `verify` needs

Definitions only: `verifyGas signature`, gas with which `verify` runs to its end when `CANARY`
holds code.
-/

namespace P256KeyVerifier

open EthLib.Execution
open EthLib.Execution.Evm

/-- Gas that suffices for `verify` when `CANARY` holds code: 18,700 for a signature of 64 bytes;
for any other, 42,300, 4 per byte of the signature, and twice the price of the memory that the call
reaches, 1,248 bytes and the signature's length rounded up to a multiple of 32.

Both count 990 for the dispatcher, the ABI decoder and the check of the key, and 200 for the
return of the result word.

For 64 bytes, the branch spends at most 17,173: 248 to encode the hash, 3,146 for the call of
SHA-256, 496 for the check of the curve, 13,189 for `verifySignature`, whose call of P256VERIFY
costs 6,900 and may pay for two cold addresses, and 94 between them. Memory reaches 1,312 bytes,
whose price, 243 when paid twice, makes 18,606.

For another length `n`, the branch spends at most `41,054 + 4 * n`: 4,157 and 3 per byte for the
length checks, the Base64 encoding of the hash and the copies of the client data and the
authenticator data; 1,036 for the checks of `WebAuthnValidation.verify`; 22,275 and 1 per byte
for Solady's `WebAuthn.verify`, with its two calls of SHA-256 and `verifySignature`; 13,451 for
the return, with `hasPrecompileOrVerifier` when the signature is refused; and 135 between them.
The price of memory is counted twice: once along the branch and once for the return. -/
def verifyGas (signature : ByteArray) : Nat :=
  if signature.size = 64 then 18700
  else 42300 + 4 * signature.size +
    2 * memoryGasCost (1248 + (signature.size + 31) / 32 * 32)

end P256KeyVerifier
