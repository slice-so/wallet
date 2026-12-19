import WeightedValidator.Code
import WeightedValidator.Spec

/-!
# Hashes, checked when this file builds

Build-time tests, run by Lean's interpreter (not theorems): EthLib's Keccak-256 of `CODE` is
`CODE_HASH`, and the number holds exactly `CODE_SIZE` bytes, its first byte nonzero; and the domain and
message type hashes match their strings, and the name and version hashes match their documented values.
-/

namespace WeightedValidator

open EthLib.Cryptography.Hash.Keccak (keccak256)

/-- Keccak-256 of the UTF-8 bytes of a string, as a number. -/
def keccakString (s : String) : Nat := (EthLib.Base.U256.fromBeBytes (keccak256 s.toUTF8)).toNat

#guard CODE_NAT < 256 ^ CODE_SIZE ∧ 256 ^ (CODE_SIZE - 1) ≤ CODE_NAT

#guard (EthLib.Base.U256.fromBeBytes (keccak256 CODE)).toNat == CODE_HASH

#guard keccakString "EIP712Domain(string name,string version,address verifyingContract)" ==
  DOMAIN_TYPEHASH

#guard NAME_HASH == 0x428d091a20e2572bb91a5f782fd623849bd5f61ab1387b2847b6d49b40e3cba7

#guard VERSION_HASH == 0xae209a0b48f21c054280f2455d32cf309387644879d9acbd8ffc199163811885

#guard keccakString "WeightedMessage(bytes32 hash,bytes32 installHash)" == MESSAGE_TYPEHASH

#guard keccakString "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)" ==
  0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f

#guard keccakString "WeightedUserOperation(bytes32 userOpHash,bytes32 installHash)" ==
  0x1945e9a5838b773217a68a6c564be1067189076c7dafa505dd5ba0fe2baf3968

end WeightedValidator
