import WeightedValidator.Code
import WeightedValidator.Spec

/-!
# Hashes, checked when this file builds

Build-time tests, run by Lean's interpreter (not theorems): EthLib's Keccak-256 of `CODE` is
`CODE_HASH`, and the number holds exactly `CODE_SIZE` bytes, its first byte nonzero; and the
type hashes match their strings, and the name and version hashes match their documented values.
-/

namespace WeightedValidator

open EthLib.Base (Address)
open EthLib.Cryptography.Hash.Keccak (keccak256)
open EthLib.Execution.Evm (keccak)

/-- Keccak-256 of the UTF-8 bytes of a string, as a number. -/
def keccakString (s : String) : Nat := (EthLib.Base.U256.fromBeBytes (keccak256 s.toUTF8)).toNat

#guard CODE_NAT < 256 ^ CODE_SIZE ∧ 256 ^ (CODE_SIZE - 1) ≤ CODE_NAT

#guard (EthLib.Base.U256.fromBeBytes (keccak256 CODE)).toNat == CODE_HASH

/- `check-contract.sh` checks the address and each chain's guard against `addresses.json`.
`constructorValues` leaves the deployment chain free, so check that word separately. -/
private def validatorAddress : Address := Address.ofNat 0x83c81ad23A7dA2B73Cb81bd14A2D4CeEE3631866

private def matchesDeployment (chainId expected : Nat) : Bool :=
  let self := validatorAddress.toU256
  let imm : Immutables :=
    { cachedThis := self
      cachedChainId := BitVec.ofNat 256 chainId
      cachedNameHash := BitVec.ofNat 256 NAME_HASH
      cachedVersionHash := BitVec.ofNat 256 VERSION_HASH
      cachedDomainSeparator := keccak (domainBytes self.toNat chainId) }
  letI : Decidable (constructorValues validatorAddress imm) := by
    unfold constructorValues
    infer_instance
  imm.cachedChainId.toNat == chainId && decide (constructorValues validatorAddress imm) &&
    (keccak (codeWith imm)).toNat == expected

#guard matchesDeployment 1 0xa7e669299271abba6015e662ddbb280d7d28fea577d63f62ae63c4aff4eaa339
#guard matchesDeployment 10 0xdfb1331222b3148552a81d8de9bf16f107654d0f56eb1add529d39d2af5ea584
#guard matchesDeployment 8453 0xc5fbf919338990d58d9508c9ddbd281374abaaa5560361a3ebd1c94f8e8fdb78
#guard matchesDeployment 42161 0x3b3375c2271015dcff59bec86b7883850c3b0103097e7cdb0f12288449427ab2

#guard keccakString "EIP712Domain(string name,string version,address verifyingContract)" ==
  DOMAIN_TYPEHASH

#guard NAME_HASH == 0x428d091a20e2572bb91a5f782fd623849bd5f61ab1387b2847b6d49b40e3cba7

#guard VERSION_HASH == 0xae209a0b48f21c054280f2455d32cf309387644879d9acbd8ffc199163811885

#guard keccakString "WeightedMessage(bytes32 hash,bytes32 installHash)" == MESSAGE_TYPEHASH

#guard keccakString "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)" ==
  CHAIN_DOMAIN_TYPEHASH

#guard keccakString "WeightedUserOperation(bytes32 userOpHash,bytes32 installHash)" ==
  USER_OPERATION_TYPEHASH

#guard keccakString "Proposal(address account,bytes32 id,bytes callData,uint256 nonce,bytes32 installHash)" ==
  PROPOSAL_TYPEHASH

#guard keccakString "WeightedUserOperations(bytes32 root)" ==
  USER_OPERATIONS_TYPEHASH

#guard keccakString "WeightedProposals(bytes32 root)" ==
  PROPOSALS_TYPEHASH

end WeightedValidator
