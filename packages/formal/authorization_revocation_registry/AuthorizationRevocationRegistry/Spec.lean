import BytecodeLogic.Erc7913

/-!
# What `AuthorizationRevocationRegistry` does

Definitions only, written from the contract's source and the formats it follows (Solidity's ABI
and storage layout, EIP-712, ERC-5267), not from its bytecode:

- `selector`, `argument`, `bytesArgument`: the function and the arguments that call data names,
  and `revokeCalldata`, `revokeBySigCalldata`, `currentEpochCalldata`, `statusCalldata`,
  `revokedCalldata`: the canonical call data of each function that takes arguments;
- `revokedSlot`, `epochSlot`, `isRevoked`, `epochOf`: where the registry keeps a revocation and an
  epoch, and what it reads there;
- `Writes`, `Revokes`, `Advances`: what a call changes, the state and the logs;
- `digest`, `ecdsaAuthorizes`: the EIP-712 hash that an issuer signs, and the signature of an
  issuer that holds no code;
- `statusOutput`, `domainOutput`: what the views return.

Byte strings are `ByteArray`s; words and addresses are numbers. The byte helpers (`beBytes`,
`word`, `beAt`, `slice`) are `bytecode_logic`'s `BytecodeLogic/Bytes.lean`, and the ABI's encoding
of a byte string (`encodeBytes`) is its `BytecodeLogic/Erc7913.lean`. `CodeHash.lean` checks, as
it builds, that each constant below is the hash or the string it stands for, and a word that the
code holds.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Address U256 Bytes32)
open EthLib.Execution.Evm (keccak)
open EthLib.Execution.Blocks (Log)
open EthLib.Execution.State (TransactionState)
open BytecodeLogic

/-! ## Call data -/

/-- `revoke(bytes32)`. -/
def REVOKE_SELECTOR : Nat := 0xb75c7dc6

/-- `revokeBySig(address,bytes32,bytes)`. -/
def REVOKE_BY_SIG_SELECTOR : Nat := 0x40c534e6

/-- `advanceEpoch()`. -/
def ADVANCE_EPOCH_SELECTOR : Nat := 0x3cf80e6c

/-- `currentEpoch(address)`. -/
def CURRENT_EPOCH_SELECTOR : Nat := 0x0736e19f

/-- `status(address,bytes32)`. -/
def STATUS_SELECTOR : Nat := 0xd6d76ed5

/-- `revoked(address,bytes32)`. -/
def REVOKED_SELECTOR : Nat := 0xe46e3846

/-- `REVOKE_TYPEHASH()`. -/
def REVOKE_TYPEHASH_SELECTOR : Nat := 0x8a732227

/-- `eip712Domain()`. -/
def EIP712_DOMAIN_SELECTOR : Nat := 0x84b0196e

/-- The function that call data names: its first four bytes, as a number. -/
def selector (data : ByteArray) : Nat := beAt data 0 4

/-- Word `i` of the arguments: the 32 bytes of the call data from `4 + 32 * i`. -/
def argument (data : ByteArray) (i : Nat) : Nat := beAt data (4 + 32 * i) 32

/-- The `bytes` argument whose offset is word `i` of the arguments: at that offset from the start
of the arguments, a word that is its length, then its bytes. -/
def bytesArgument (data : ByteArray) (i : Nat) : ByteArray :=
  let start := 4 + argument data i
  slice data (start + 32) (start + 32 + beAt data start 32)

/-- The call data of `revoke(id)`. -/
def revokeCalldata (id : Nat) : ByteArray := beBytes 4 REVOKE_SELECTOR ++ word id

/-- The call data of `revokeBySig(issuer, id, signature)`, in the ABI's canonical encoding: the
selector, the head (`issuer`, `id`, the offset of `signature`), then the tail. -/
def revokeBySigCalldata (issuer id : Nat) (signature : ByteArray) : ByteArray :=
  beBytes 4 REVOKE_BY_SIG_SELECTOR ++ word issuer ++ word id ++ word 0x60 ++
    encodeBytes signature

/-- The call data of `currentEpoch(issuer)`. -/
def currentEpochCalldata (issuer : Nat) : ByteArray :=
  beBytes 4 CURRENT_EPOCH_SELECTOR ++ word issuer

/-- The call data of `status(issuer, id)`. -/
def statusCalldata (issuer id : Nat) : ByteArray :=
  beBytes 4 STATUS_SELECTOR ++ word issuer ++ word id

/-- The call data of `revoked(issuer, id)`. -/
def revokedCalldata (issuer id : Nat) : ByteArray :=
  beBytes 4 REVOKED_SELECTOR ++ word issuer ++ word id

/-! ## Storage -/

/-- The key of a slot of storage. -/
def slotKey (slot : Nat) : Bytes32 := U256.toBeBytes (BitVec.ofNat 256 slot)

/-- The slot of `revoked[issuer][id]`, a mapping of mappings at slot 0, as Solidity lays it out:
`keccak256(id ‖ keccak256(issuer ‖ 0))`, with EthLib's Keccak-256. -/
def revokedSlot (issuer id : Nat) : Nat :=
  (keccak (word id ++ word (keccak (word issuer ++ word 0)).toNat)).toNat

/-- The slot of `_currentEpoch[issuer]`, a mapping at slot 1: `keccak256(issuer ‖ 1)`. -/
def epochSlot (issuer : Nat) : Nat := (keccak (word issuer ++ word 1)).toNat

/-- The word that `state` holds at a slot of the account `registry`. -/
def slotWord (state : TransactionState) (registry : Address) (slot : Nat) : Nat :=
  (state.getStorage registry (slotKey slot)).toNat

/-- What `revoked(issuer, id)` reads: whether the lowest byte of the slot is not zero. -/
def isRevoked (state : TransactionState) (registry : Address) (issuer id : Nat) : Bool :=
  slotWord state registry (revokedSlot issuer id) % 256 ≠ 0

/-- What `currentEpoch(issuer)` reads: the lowest 8 bytes of the slot. -/
def epochOf (state : TransactionState) (registry : Address) (issuer : Nat) : Nat :=
  slotWord state registry (epochSlot issuer) % 2 ^ 64

/-! ## What a call changes -/

/-- `after` is `before` with the word `value` at one slot of the account `registry`: every other
word of storage, every account, every word of transient storage and the code at every code hash
read as in `before`. -/
structure Writes (before after : TransactionState) (registry : Address) (slot value : Nat) :
    Prop where
  /-- The slot holds `value`. -/
  written : slotWord after registry slot = value
  /-- Every other word of storage, of every account, is that of `before`. -/
  storage : ∀ address key, address ≠ registry ∨ key ≠ slotKey slot →
    after.getStorage address key = before.getStorage address key
  /-- Every account is that of `before`. -/
  accounts : ∀ address, after.getAccountOptional address = before.getAccountOptional address
  /-- Every word of transient storage is that of `before`. -/
  transient : ∀ address key,
    after.getTransientStorage address key = before.getTransientStorage address key
  /-- The code at every code hash is that of `before`. -/
  codes : ∀ codeHash, after.getCode codeHash = before.getCode codeHash

/-- `keccak256("Revoked(address,bytes32)")`, the first topic of the log of a revocation. -/
def REVOKED_TOPIC : Nat := 0x6e70be4be1a4aebd688b5523bd8b6278acac3963d71ebf2bd5ea50757047664b

/-- `keccak256("EpochAdvanced(address,uint64)")`, the first topic of the log of an epoch. -/
def EPOCH_ADVANCED_TOPIC : Nat :=
  0xf44f5b3a2b308940f48386ad43fe8c1a3678ba85ce8894c46e07275d218a4e77

/-- The log `Revoked(issuer, id)` of the account `registry`: both arguments are topics, and it
has no data. -/
def revokedLog (registry : Address) (issuer id : Nat) : Log :=
  { address := registry
    topics := [slotKey REVOKED_TOPIC, slotKey issuer, slotKey id]
    data := .empty }

/-- The log `EpochAdvanced(issuer, epoch)` of the account `registry`: the issuer is a topic, and
the epoch is the data, a word. -/
def epochLog (registry : Address) (issuer epoch : Nat) : Log :=
  { address := registry
    topics := [slotKey EPOCH_ADVANCED_TOPIC, slotKey issuer]
    data := word epoch }

/-- The call revokes `id` for `issuer`: it sets the lowest byte of the slot of
`revoked[issuer][id]` to 1, keeps the other bytes of the slot and everything else of the state,
and appends the log `Revoked(issuer, id)` to the logs. -/
structure Revokes (before after : TransactionState) (logs logs' : Array Log)
    (registry : Address) (issuer id : Nat) : Prop where
  /-- The state is `before` with the lowest byte of the slot set to 1. -/
  writes : Writes before after registry (revokedSlot issuer id)
    (slotWord before registry (revokedSlot issuer id) / 256 * 256 + 1)
  /-- One log follows the logs that were there. -/
  logs : logs' = logs.push (revokedLog registry issuer id)

/-- The call advances the epoch of `issuer`: the epoch is below `2 ^ 64 - 1`, the call adds one
to the word of the slot of `_currentEpoch[issuer]`, keeps everything else of the state, and
appends the log `EpochAdvanced(issuer, epoch)` with the epoch it reaches. -/
structure Advances (before after : TransactionState) (logs logs' : Array Log)
    (registry : Address) (issuer : Nat) : Prop where
  /-- The epoch can grow. -/
  room : epochOf before registry issuer < 2 ^ 64 - 1
  /-- The state is `before` with one added to the word of the slot. -/
  writes : Writes before after registry (epochSlot issuer)
    (slotWord before registry (epochSlot issuer) + 1)
  /-- One log follows the logs that were there. -/
  logs : logs' = logs.push (epochLog registry issuer (epochOf before registry issuer + 1))

/-! ## The signature of an issuer -/

/-- `keccak256("EIP712Domain(string name,string version,uint256 chainId,address
verifyingContract)")`. -/
def DOMAIN_TYPEHASH : Nat := 0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f

/-- `keccak256("ERC-8128 Delegation Registry")`. -/
def NAME_HASH : Nat := 0x98ddd24e375d91d91e91eca5939bd37a7f4f0a531c7c4406810b72b639ad9eed

/-- `keccak256("1")`. -/
def VERSION_HASH : Nat := 0xc89efdaa54c0f20c7adf612882df0950f5a951637e0307cdcb4c672f298b8bc6

/-- `keccak256("Revocation(address issuer,bytes32 id)")`, which `REVOKE_TYPEHASH()` returns. -/
def REVOKE_TYPEHASH : Nat := 0x91ea3e2ee0b6d8c32d05e23ebb6ca8998f91a2896a77216ab0bf4fbc749edf2a

/-- The EIP-712 hash that an issuer signs to revoke `id`: `Revocation(issuer, id)` under the
domain `ERC-8128 Delegation Registry`, version `1`, the chain `chainId` and the verifying contract
`registry` (the account that runs the code), with EthLib's Keccak-256. -/
def digest (chainId registry issuer id : Nat) : Nat :=
  (keccak (beBytes 2 0x1901 ++
    word (keccak (word DOMAIN_TYPEHASH ++ word NAME_HASH ++ word VERSION_HASH ++ word chainId ++
      word registry)).toNat ++
    word (keccak (word REVOKE_TYPEHASH ++ word issuer ++ word id)).toNat)).toNat

/-- The largest `s` that the contract takes, half the order of secp256k1's group, rounded down. -/
def HALF_ORDER : Nat := 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0

/-- The word that the ECRECOVER precompile, as EthLib defines it, gives for a hash and a signature
`v`, `r`, `s`: its 32-byte output, or 0 when it gives none. -/
def recovered (hash v r s : Nat) : Nat :=
  let out := EthLib.Execution.Evm.Precompiles.Ecrecover.compute
    (word hash ++ word v ++ word r ++ word s)
  if out.size = 32 then beAt out 0 32 else 0

/-- The signature of an issuer that holds no code: exactly 65 bytes `r(32) ‖ s(32) ‖ v(1)`, with
`v` 27 or 28 and `s` at most `HALF_ORDER`, from which ECRECOVER gives the issuer's address, which
is not zero. -/
def ecdsaAuthorizes (issuer hash : Nat) (signature : ByteArray) : Prop :=
  signature.size = 65 ∧
    let r := beAt signature 0 32
    let s := beAt signature 32 32
    let v := beAt signature 64 1
    (v = 27 ∨ v = 28) ∧ s ≤ HALF_ORDER ∧
    recovered hash v r s % 2 ^ 160 ≠ 0 ∧ recovered hash v r s % 2 ^ 160 = issuer

/-! ## What the views return -/

/-- What `status(issuer, id)` returns: whether `id` is revoked, a word that is 1 or 0, then the
epoch of the issuer, a word. -/
def statusOutput (state : TransactionState) (registry : Address) (issuer id : Nat) : ByteArray :=
  word (if isRevoked state registry issuer id then 1 else 0) ++
    word (epochOf state registry issuer)

/-- `ERC-8128 Delegation Registry`, the name of the EIP-712 domain. -/
def DOMAIN_NAME : ByteArray :=
  ⟨#[0x45, 0x52, 0x43, 0x2d, 0x38, 0x31, 0x32, 0x38, 0x20, 0x44, 0x65, 0x6c, 0x65, 0x67, 0x61,
    0x74, 0x69, 0x6f, 0x6e, 0x20, 0x52, 0x65, 0x67, 0x69, 0x73, 0x74, 0x72, 0x79]⟩

/-- `1`, the version of the EIP-712 domain. -/
def DOMAIN_VERSION : ByteArray := ⟨#[0x31]⟩

/-- What `eip712Domain()` returns (ERC-5267), in the ABI's canonical encoding: the fields `0x0f`
(name, version, chain and verifying contract), the offsets of the name and of the version, the
chain, the registry, a zero salt and the offset of the extensions, then the name, the version and
an empty list of extensions. -/
def domainOutput (chainId registry : Nat) : ByteArray :=
  word (0x0f * 2 ^ 248) ++ word 0xe0 ++ word 0x120 ++ word chainId ++ word registry ++ word 0 ++
    word 0x160 ++ encodeBytes DOMAIN_NAME ++ encodeBytes DOMAIN_VERSION ++ word 0

end AuthorizationRevocationRegistry
