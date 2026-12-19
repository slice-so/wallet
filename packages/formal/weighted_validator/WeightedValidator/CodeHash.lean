import WeightedValidator.Code
import WeightedValidator.Spec

/-!
# Hashes, checked when this file builds

Build-time tests, run by Lean's interpreter (not theorems): EthLib's Keccak-256 of `CODE` is
`CODE_HASH`, and the number holds exactly `CODE_SIZE` bytes, its first byte nonzero; and the four
constants of the digest in `Spec.lean`, the words that the code pushes, are the Keccak-256 of the
strings the contract's source hashes.
-/

namespace WeightedValidator

open EthLib.Cryptography.Hash.Keccak (keccak256)

/-- Keccak-256 of the UTF-8 bytes of a string, as a number. -/
def keccakString (s : String) : Nat := (EthLib.Base.U256.fromBeBytes (keccak256 s.toUTF8)).toNat

#guard CODE_NAT < 256 ^ CODE_SIZE ∧ 256 ^ (CODE_SIZE - 1) ≤ CODE_NAT

#guard (EthLib.Base.U256.fromBeBytes (keccak256 CODE)).toNat == CODE_HASH

#guard keccakString "EIP712Domain(string name,string version,address verifyingContract)" ==
  DOMAIN_TYPEHASH

#guard keccakString "WeightedValidator" == NAME_HASH

#guard keccakString "0.0.1" == VERSION_HASH

#guard keccakString "WeightedMessage(bytes32 hash,bytes32 installHash)" == MESSAGE_TYPEHASH

end WeightedValidator
