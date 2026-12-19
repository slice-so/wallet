import WeightedValidator.Code
import BytecodeLogic.Signatures

/-! The message and operation formats of WeightedValidator and the configuration of its caller. -/

namespace WeightedValidator

open EthLib.Base (Address U256 byteAtOrZero)
open EthLib.Execution.Evm (keccak)
open EthLib.Execution.State (TransactionState)
open BytecodeLogic

def messageCalldata (sender hash : Nat) (signature : ByteArray) : ByteArray :=
  beBytes 4 0xf551e2ee ++ word sender ++ word hash ++ word 96 ++ encodeBytes signature

def messageWord (accepted : Bool) : ByteArray :=
  word ((if accepted then 0x1626ba7e else 0xffffffff) * 2 ^ 224)

def DOMAIN_TYPEHASH : Nat := 0x91ab3d17e3a50a9d89e63fd30b92be7f5336b03b287bb946787a83a9d62a2766
def NAME_HASH : Nat := (keccak "WeightedValidator".toUTF8).toNat
def VERSION_HASH : Nat := (keccak "0.0.1".toUTF8).toNat
def MESSAGE_TYPEHASH : Nat := 0xc4c9df17a4d0fd60cdd9ba8e9c34c204777211b0b636a8fdb5b62ab772a3ec5a

/-- WeightedMessage under the domain without a chain id. -/
def digest (self hash installHash : Nat) : Nat :=
  (keccak (beBytes 2 0x1901 ++
    word (keccak (word DOMAIN_TYPEHASH ++ word NAME_HASH ++ word VERSION_HASH ++ word self)).toNat ++
    word (keccak (word MESSAGE_TYPEHASH ++ word hash ++ word installHash)).toNat)).toNat

structure Configuration where
  threshold : Nat
  installHash : Nat
  weight : Nat → Nat

/-- Slots of weightedStorage, installHash and owners[signer][account], respectively.
The threshold follows the uint24 total weight. An owner's weight starts at bit zero. -/
def installed (state : TransactionState) (self account : Address) : Configuration :=
  let read (slot : Nat) :=
    (state.getStorage self (U256.toBeBytes (keccak (word account.toU256.toNat ++ word slot)))).toNat
  { threshold := read 0 / 2 ^ 24 % 2 ^ 24
    installHash := read 3
    weight := fun signer => read (keccak (word signer ++ word 1)).toNat % 2 ^ 24 }

inductive Approval where
  | wallet (signature : ByteArray)
  | key (signer signature : ByteArray)

/-- One approval and the first offset after it. Both key lengths count bytes, big-endian. -/
def nextApproval (data : ByteArray) (pos : Nat) : Option (Approval × Nat) :=
  match (byteAtOrZero data pos).toNat with
  | 0 => if pos + 66 ≤ data.size then
           some (.wallet (slice data (pos + 1) (pos + 66)), pos + 66)
         else none
  | 1 =>
    let n := beAt data (pos + 1) 2
    let stop := pos + 3 + n
    let last := stop + 2 + beAt data stop 2
    if 20 < n ∧ last ≤ data.size then
      some (.key (slice data (pos + 3) stop) (slice data (stop + 2) last), last)
    else none
  | _ => none

/-- Parsing consumes the entire signature. -/
inductive Parsed (data : ByteArray) : Nat → List Approval → Prop where
  | done : Parsed data data.size []
  | more {pos next a rest} : nextApproval data pos = some (a, next) →
      Parsed data next rest → Parsed data pos (a :: rest)

def signerId (bound : Nat) : Approval → Nat
  | .wallet sig => recovered bound sig % 2 ^ 160
  | .key signer _ => (keccak signer).toNat % 2 ^ 160

def confirmed (answers : Nat → ByteArray → Bool) (bound : Nat) : Approval → Prop
  | .wallet _ => True
  | .key signer sig => answers (beAt signer 0 20)
      (verifyCalldata (slice signer 20 signer.size) bound sig) = true

/-- Nonzero, strictly increasing IDs, positive weights, and the first crossing on the last
approval. The caller's configuration supplies both the weights and the bound install hash. -/
def accepts (answers : Nat → ByteArray → Bool) (self hash : Nat) (cfg : Configuration)
    (signature : ByteArray) : Prop :=
  let bound := digest self hash cfg.installHash
  ∃ prior last, Parsed signature 0 (prior ++ [last]) ∧
    (0 :: (prior ++ [last]).map (signerId bound)).Pairwise (· < ·) ∧
    (∀ a ∈ prior ++ [last], 0 < cfg.weight (signerId bound a) ∧ confirmed answers bound a) ∧
    let total := (prior.map (fun a => cfg.weight (signerId bound a))).sum
    total < cfg.threshold ∧ cfg.threshold ≤ total + cfg.weight (signerId bound last)

/-- EntryPoint's packed operation, including the four dynamic byte strings. -/
structure PackedUserOperation where
  sender : Address
  nonce : U256
  initCode : ByteArray
  callData : ByteArray
  accountGasLimits : U256
  preVerificationGas : U256
  gasFees : U256
  paymasterAndData : ByteArray
  signature : ByteArray

/-- The ABI tuple starts with nine words. Its offsets are relative to the tuple. -/
def opTuple (op : PackedUserOperation) : ByteArray :=
  let init := encodeBytes op.initCode
  let calls := encodeBytes op.callData
  let pay := encodeBytes op.paymasterAndData
  let callOffset := 288 + init.size
  let payOffset := callOffset + calls.size
  word op.sender.toU256.toNat ++ word op.nonce.toNat ++ word 288 ++ word callOffset ++
    word op.accountGasLimits.toNat ++ word op.preVerificationGas.toNat ++ word op.gasFees.toNat ++
    word payOffset ++ word (payOffset + pay.size) ++ init ++ calls ++ pay ++ encodeBytes op.signature

/-- validateUserOp takes the dynamic tuple and the raw userOpHash. -/
def opCalldata (op : PackedUserOperation) (hash : Nat) : ByteArray :=
  beBytes 4 0x97003203 ++ word 64 ++ word hash ++ opTuple op

/-- The validation data returned by validateUserOp. -/
def opWord (accepted : Bool) : ByteArray := word (if accepted then 0 else 1)

def CHAIN_DOMAIN_TYPEHASH : Nat := 0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f

def PROPOSAL_TYPEHASH : Nat := 0x52d00d2f3f5b58e0009af2b7e642e036abfa00e702f9776654a3180225047d4c

def USER_OPERATION_TYPEHASH : Nat := 0x1945e9a5838b773217a68a6c564be1067189076c7dafa505dd5ba0fe2baf3968

def USER_OPERATIONS_TYPEHASH : Nat := 0xc64fa2ed812f896c52cb5622358c94f0e3fc49f93181df319e4a5f19e521b8f8

def PROPOSALS_TYPEHASH : Nat := 0x96c57e93b1325c7eee84caa0c054c0f79f511ffc1f57dbed5557c37ffe2971ac

/-- The five words hashed by EIP712._buildDomainSeparator. -/
def domainBytes (self chainId : Nat) : ByteArray :=
  word CHAIN_DOMAIN_TYPEHASH ++
    word NAME_HASH ++ word VERSION_HASH ++ word chainId ++ word self

/-- The constructor caches the deployment chain, which may differ from the current chain. -/
def constructorValues (self : Address) (imm : Immutables) : Prop :=
  imm.cachedThis = self.toU256 ∧
  imm.cachedNameHash.toNat = NAME_HASH ∧ imm.cachedVersionHash.toNat = VERSION_HASH ∧
  imm.cachedDomainSeparator = keccak (domainBytes self.toU256.toNat imm.cachedChainId.toNat)

/-- _hashForMode omits the chain id for replayable operations and both signed roots. -/
def hashForMode (self chainId : Nat) (replayable : Bool) (structHash : Nat) : Nat :=
  let domain := if replayable then
      word DOMAIN_TYPEHASH ++ word NAME_HASH ++ word VERSION_HASH ++ word self
    else
      domainBytes self chainId
  (keccak (beBytes 2 0x1901 ++ word (keccak domain).toNat ++ word structHash)).toNat

/-- validateUserOp reads the replayable bit from the high byte of the nonce. -/
def replayableMode (op : PackedUserOperation) : Bool := op.nonce.toNat.testBit 254

/-- Proposal binds the operation sender, root id zero, calls, nonce and caller's install hash. -/
def proposalHash (self chainId installHash : Nat) (op : PackedUserOperation) : Nat :=
  hashForMode self chainId (replayableMode op)
    (keccak (word PROPOSAL_TYPEHASH ++ word op.sender.toU256.toNat ++ word 0 ++
      word (keccak op.callData).toNat ++ word op.nonce.toNat ++ word installHash)).toNat

/-- WeightedUserOperation binds the supplied hash and the same install hash. -/
def finalHash (self chainId installHash : Nat) (op : PackedUserOperation) (hash : Nat) : Nat :=
  hashForMode self chainId (replayableMode op)
    (keccak (word USER_OPERATION_TYPEHASH ++ word hash ++ word installHash)).toNat

/-- _verifyUserOp always checks the last approval. Its signer may have signed the proposal. -/
def opApprovals (answers : Nat → ByteArray → Bool) (cfg : Configuration)
    (proposal final : Nat) (signature : ByteArray) : Prop :=
  0 < cfg.threshold ∧
  ∃ prior last, Parsed signature 0 (prior ++ [last]) ∧
    let ids := prior.map (signerId proposal)
    let id := signerId final last
    (0 :: ids).Pairwise (· < ·) ∧
    (∀ a ∈ prior, 0 < cfg.weight (signerId proposal a) ∧ confirmed answers proposal a) ∧
    0 < id ∧ 0 < cfg.weight id ∧ confirmed answers final last ∧
    cfg.threshold ≤ (ids.map cfg.weight).sum + (if id ∈ ids then 0 else cfg.weight id)

/-- One sorted pair in _merkleRoot, encoded as two big-endian words. -/
def merklePair (node sibling : Nat) : Nat :=
  (keccak (word (min node sibling) ++ word (max node sibling))).toNat

/-- The named root and all counted siblings must fit, and the proof must reach that root. -/
def merkleProof (sig : ByteArray) (offset leaf root next : Nat) : Prop :=
  let count := (byteAtOrZero sig (offset + 32)).toNat
  root = beAt sig offset 32 ∧ next = offset + 33 + count * 32 ∧ next ≤ sig.size ∧
    (List.range count).foldl (fun node i =>
      merklePair node (beAt sig (offset + 33 + i * 32) 32)) leaf = root

/-- _verifyOperations reads the final proof first, then the proposal proof and approvals. -/
def batchApprovals (answers : Nat → ByteArray → Bool) (cfg : Configuration)
    (self proposal final : Nat) (sig : ByteArray) : Prop :=
  ∃ root mid proposalRoot next,
    merkleProof sig 1 final root mid ∧ merkleProof sig mid proposal proposalRoot next ∧
    opApprovals answers cfg
      (hashForMode self 0 true
        (keccak (word PROPOSALS_TYPEHASH ++ word proposalRoot)).toNat)
      (hashForMode self 0 true
        (keccak (word USER_OPERATIONS_TYPEHASH ++ word root)).toNat)
      (slice sig next sig.size)

/-- validateUserOp uses the caller's installation for both signature formats. -/
def acceptsOp (answers : Nat → ByteArray → Bool) (state : TransactionState)
    (self caller : Address) (chainId : Nat) (op : PackedUserOperation) (hash : Nat) : Prop :=
  let cfg := installed state self caller
  let proposal := proposalHash self.toU256.toNat chainId cfg.installHash op
  let final := finalHash self.toU256.toNat chainId cfg.installHash op hash
  if byteAtOrZero op.signature 0 = 0xff then
    batchApprovals answers cfg self.toU256.toNat proposal final op.signature
  else opApprovals answers cfg proposal final op.signature

end WeightedValidator
