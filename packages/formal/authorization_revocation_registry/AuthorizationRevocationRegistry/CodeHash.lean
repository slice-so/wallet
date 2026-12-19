import AuthorizationRevocationRegistry.Code
import AuthorizationRevocationRegistry.Assumptions

/-!
# Hashes and constants, checked when this file builds

Build-time tests, run by Lean's interpreter (not theorems): EthLib's Keccak-256 of `CODE` is
`CODE_HASH`, and the number holds exactly `CODE_SIZE` bytes, its first byte nonzero; each constant
of `Spec.lean` and `Assumptions.lean` is the Keccak-256 of the string it stands for, or the string
itself; and each is a word that the code holds.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Cryptography.Hash.Keccak (keccak256)
open BytecodeLogic

/-- Keccak-256 of the UTF-8 bytes of a string, as a number. -/
def keccakString (s : String) : Nat := (EthLib.Base.U256.fromBeBytes (keccak256 s.toUTF8)).toNat

/-- The selector of a function: the first four bytes of the Keccak-256 of its signature. -/
def selectorOf (signature : String) : Nat := keccakString signature / 2 ^ 224

#guard CODE_NAT < 256 ^ CODE_SIZE ∧ 256 ^ (CODE_SIZE - 1) ≤ CODE_NAT

#guard (EthLib.Base.U256.fromBeBytes (keccak256 CODE)).toNat == CODE_HASH

/- The selectors, and the four bytes that the dispatcher compares the call data with. -/
#guard selectorOf "revoke(bytes32)" == REVOKE_SELECTOR && beAt CODE 0x36 4 == REVOKE_SELECTOR

#guard selectorOf "revokeBySig(address,bytes32,bytes)" == REVOKE_BY_SIG_SELECTOR &&
  beAt CODE 0x71 4 == REVOKE_BY_SIG_SELECTOR

#guard selectorOf "advanceEpoch()" == ADVANCE_EPOCH_SELECTOR &&
  beAt CODE 0x66 4 == ADVANCE_EPOCH_SELECTOR

#guard selectorOf "currentEpoch(address)" == CURRENT_EPOCH_SELECTOR &&
  beAt CODE 0x5b 4 == CURRENT_EPOCH_SELECTOR

#guard selectorOf "status(address,bytes32)" == STATUS_SELECTOR &&
  beAt CODE 0x41 4 == STATUS_SELECTOR

#guard selectorOf "revoked(address,bytes32)" == REVOKED_SELECTOR &&
  beAt CODE 0x4c 4 == REVOKED_SELECTOR

#guard selectorOf "REVOKE_TYPEHASH()" == REVOKE_TYPEHASH_SELECTOR &&
  beAt CODE 0x2b 4 == REVOKE_TYPEHASH_SELECTOR

#guard selectorOf "eip712Domain()" == EIP712_DOMAIN_SELECTOR &&
  beAt CODE 0x7c 4 == EIP712_DOMAIN_SELECTOR

/- The topics, which the code pushes before `LOG3` in `_revoke` and `LOG2` in `advanceEpoch`. -/
#guard keccakString "Revoked(address,bytes32)" == REVOKED_TOPIC &&
  beAt CODE 0x6b2 32 == REVOKED_TOPIC

#guard keccakString "EpochAdvanced(address,uint64)" == EPOCH_ADVANCED_TOPIC &&
  beAt CODE 0x2fb 32 == EPOCH_ADVANCED_TOPIC

/- The constants of the digest, which `_revocationDigest` pushes. -/
#guard keccakString
    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)" ==
  DOMAIN_TYPEHASH && beAt CODE 0x32f 32 == DOMAIN_TYPEHASH

#guard keccakString "ERC-8128 Delegation Registry" == NAME_HASH &&
  beAt CODE 0x359 32 == NAME_HASH

#guard keccakString "1" == VERSION_HASH && beAt CODE 0x37e 32 == VERSION_HASH

#guard keccakString "Revocation(address issuer,bytes32 id)" == REVOKE_TYPEHASH &&
  beAt CODE 0x3ca 32 == REVOKE_TYPEHASH && beAt CODE 0x1ac 32 == REVOKE_TYPEHASH

/- The largest `s`, which `_isValidIssuerSignature` pushes, and half the order of secp256k1. -/
#guard beAt CODE 0x548 32 == HALF_ORDER &&
  HALF_ORDER == 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141 / 2

/- ERC-1271's selector, which `isValidERC1271SignatureNowCalldata` pushes. -/
#guard selectorOf "isValidSignature(bytes32,bytes)" == ERC1271_MAGIC &&
  beAt CODE 0x6dd 4 == ERC1271_MAGIC

/- The name and the version of the domain, as `eip712Domain` pushes them. -/
#guard DOMAIN_NAME == "ERC-8128 Delegation Registry".toUTF8 &&
  CODE.extract 0x112 0x12e == DOMAIN_NAME

#guard DOMAIN_VERSION == "1".toUTF8 && CODE.extract 0x147 0x148 == DOMAIN_VERSION

end AuthorizationRevocationRegistry
