import P256KeyVerifier.Code
import P256KeyVerifier.Assumptions

/-!
# Hashes and constants, checked when this file builds

Build-time tests, run by Lean's interpreter (not theorems): EthLib's Keccak-256 of `CODE` is
`CODE_HASH`, and the number holds exactly `CODE_SIZE` bytes, its first byte nonzero; each byte
literal of `Spec.lean` is the string it stands for; and the constants of `Spec.lean` and
`Assumptions.lean` are those that the code holds.
-/

namespace P256KeyVerifier

open EthLib.Cryptography.Hash.Keccak (keccak256)
open BytecodeLogic

#guard CODE_NAT < 256 ^ CODE_SIZE ∧ 256 ^ (CODE_SIZE - 1) ≤ CODE_NAT

#guard (EthLib.Base.U256.fromBeBytes (keccak256 CODE)).toNat == CODE_HASH

#guard CLIENT_DATA_PREFIX == "{\"type\":\"webauthn.get\",\"challenge\":\"".toUTF8

#guard BASE64URL == "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".toUTF8

/- The 36 bytes at the end of the code's instructions, which `_verifyPasskey` copies with
CODECOPY, are `CLIENT_DATA_PREFIX`. -/
#guard CODE.extract 0x1142 0x1166 == CLIENT_DATA_PREFIX

/- The words that the code pushes: `p` (in `isValidPublicKey`), `a`, `b`, and `⌊n / 2⌋` (in
`verifySignature`). -/
#guard beAt CODE 0x383 32 == P && beAt CODE 0x42f 32 == A && beAt CODE 0x3cb 32 == B &&
  beAt CODE 0x80f 32 == HALF_N

#guard HALF_N == 0x7fffffff800000007fffffffffffffffde737d56d38bcf4279dce5617e3192a8

/- The addresses that the code pushes, before `EXTCODESIZE` of `CANARY` and the call to
`FALLBACK_VERIFIER` in `verifySignature`, and in `hasPrecompileOrVerifier`. -/
#guard beAt CODE 0x7d8 14 == CANARY && beAt CODE 0x7f2 14 == FALLBACK_VERIFIER &&
  beAt CODE 0x96a 14 == FALLBACK_VERIFIER

end P256KeyVerifier
