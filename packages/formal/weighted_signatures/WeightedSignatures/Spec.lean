import WeightedValidator.Spec
import P256KeyVerifier.Assumptions
import P256KeyVerifier.Code
import CompositeKeyVerifier.Assumptions
import CompositeKeyVerifier.Code
import BytecodeLogic.VerifierRoute

/-! The signatures behind the validator's approval and weight checks. -/

namespace WeightedSignatures

open EthLib.Base (Fork byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic
open WeightedValidator

variable {fork : Fork}

/-- The assumptions on the transaction and accounts used by the three bytecode proofs. -/
structure Ready (top : Message fork) (start : TransactionState) : Prop where
  recover : PrecompileReady top start (toAddressMasked 1)
  sha : PrecompileReady top start (toAddressMasked 2)
  p256 : PrecompileReady top start (toAddressMasked 0x100)
  zero : P256KeyVerifier.ZeroReady top start
  fallbackCode : HasCode start P256KeyVerifier.FALLBACK_VERIFIER
  canary : HasCode start P256KeyVerifier.CANARY

/-- A member signs the composite digest. Routes are read in the validator's initial state.
For another verifier the STATICCALL is from the composite account. -/
def MemberSigned (top : Message fork) (start : TransactionState) (composite : Message fork)
    (member : ByteArray) (bound : Nat) (sig : ByteArray) : Prop :=
  let v := beAt member 0 20
  let key := slice member 20 member.size
  if member.size = 20 then 0 < v ∧ recovered bound sig % 2 ^ 160 = v
  else
    (VerifierCode top start v P256KeyVerifier.CODE →
      P256KeyVerifier.accepts P256KeyVerifier.precompileValid key bound sig) ∧
    (¬VerifierCode top start v P256KeyVerifier.CODE →
      Accepting composite start v (verifyCalldata key bound sig))

/-- The composite specification and a signature for each of its selected indices. The
verifying contract in the digest is the called account, also when the code is delegated. -/
def CompositeSigned (top : Message fork) (start : TransactionState)
    (v : Nat) (key : ByteArray) (bound : Nat) (sig : ByteArray) : Prop :=
  let address := toAddressMasked (BitVec.ofNat 256 v)
  let self := address.toU256.toNat
  ∃ (msg : Message fork) (state : TransactionState),
    VerifierMessage top state address (verifyCalldata key bound sig) msg ∧ ReadsAs state start ∧
    CompositeKeyVerifier.accepts (verifierAnswers msg state) self key bound sig ∧
    ∀ members entries,
      CompositeKeyVerifier.parseMembers key (byteAtOrZero key 1).toNat 2 = some members →
      CompositeKeyVerifier.parseEntries sig 0 = some entries →
      ∀ e ∈ entries, ∃ h : e.1 < members.length,
        MemberSigned top start msg members[e.1] (CompositeKeyVerifier.digest self bound) e.2

/-- The two proved routes require their own signature relations. Every other verifier
retains the explicit acceptance condition on the encoded request. -/
def KeySigned (top : Message fork) (start : TransactionState)
    (v : Nat) (key : ByteArray) (bound : Nat) (sig : ByteArray) : Prop :=
  (VerifierCode top start v P256KeyVerifier.CODE →
    P256KeyVerifier.accepts P256KeyVerifier.precompileValid key bound sig) ∧
  (VerifierCode top start v CompositeKeyVerifier.CODE →
    CompositeSigned top start v key bound sig) ∧
  (¬VerifierCode top start v P256KeyVerifier.CODE →
    ¬VerifierCode top start v CompositeKeyVerifier.CODE →
    Accepting top start v (verifyCalldata key bound sig))

/-- The owner is the nonzero identifier whose installed weight the validator reads. -/
def Signed (top : Message fork) (start : TransactionState) (cfg : Configuration)
    (bound : Nat) (a : Approval) : Prop :=
  let id := signerId bound a
  0 < id ∧ 0 < cfg.weight id ∧
  match a with
  | .wallet sig => sig.size = 65 ∧ recovered bound sig % 2 ^ 160 = id
  | .key signer sig =>
    KeySigned top start (beAt signer 0 20) (slice signer 20 signer.size) bound sig

/-- For any complete parse supplied by the weight checks, each prior approval and the
last one sign their respective digests, including a repeated final signer. -/
def SignedApprovals (top : Message fork) (start : TransactionState) (cfg : Configuration)
    (proposal final : Nat) (sig : ByteArray) : Prop :=
  ∀ prior last, Parsed sig 0 (prior ++ [last]) →
    (∀ a ∈ prior, Signed top start cfg proposal a) ∧ Signed top start cfg final last

def SignedMessage (top : Message fork) (start : TransactionState) (hash : Nat)
    (sig : ByteArray) : Prop :=
  let cfg := installed start top.currentTarget top.caller
  let bound := digest top.currentTarget.toU256.toNat hash cfg.installHash
  SignedApprovals top start cfg bound bound sig

/-- The direct digests or, after both Merkle proofs, the two replayable root digests. -/
def SignedOp (top : Message fork) (start : TransactionState) (op : PackedUserOperation)
    (hash : Nat) : Prop :=
  let self := top.currentTarget.toU256.toNat
  let chain := top.blockEnv.chainId.toNat
  let cfg := installed start top.currentTarget top.caller
  let proposal := proposalHash self chain cfg.installHash op
  let final := finalHash self chain cfg.installHash op hash
  if byteAtOrZero op.signature 0 = 0xff then
    ∀ root mid proposalRoot next,
      merkleProof op.signature 1 final root mid →
      merkleProof op.signature mid proposal proposalRoot next →
      SignedApprovals top start cfg
        (hashForMode self 0 true (keccak (word PROPOSALS_TYPEHASH ++ word proposalRoot)).toNat)
        (hashForMode self 0 true (keccak (word USER_OPERATIONS_TYPEHASH ++ word root)).toNat)
        (slice op.signature next op.signature.size)
  else SignedApprovals top start cfg proposal final op.signature

end WeightedSignatures
