import WeightedValidator.Proofs.OpBatchHashes
import WeightedValidator.Proofs.OpBatchSlice
import WeightedValidator.Proofs.OpUser

namespace WeightedValidator
open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos off next p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf node root offset ret sibling digest : U256}

variable {threshold final proposal : U256} {sig : ByteArray}

open EthLib.Execution.State.TransactionState (ReadsAs)

/-- _verifyOperations can return true only after both proofs and the approvals
on the suffix, using the respective typed root digests. -/
theorem opVerifyOperations {initial : State.TransactionState} {bound : Nat}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hf : .shapella ≤ fork) (ready : PrecompileReady message initial (toAddressMasked 1))
    (fit : off + sig.size ≤ message.data.size)
    (eq : slice message.data off (off + sig.size) = sig) (hs : message.data.size < 2 ^ 61)
    (lo : 128 ≤ p) (hb : p ≤ 736) (hi : p ≤ size) (hu : size ≤ 2 ^ 62)
    (ht : tail.length ≤ 11) (reads : ReadsAs state initial) :
    let cfg := installed initial message.currentTarget message.caller
    (∀ st ss output frame q t (ok : Bool), ReadsAs st initial → 128 ≤ q → q < 2 ^ 80 →
      (ok = true → batchApprovals (verifierAnswers message initial) cfg
        message.currentTarget.toU256.toNat proposal.toNat final.toNat sig) →
      KnownAny (codeWith imm) message 0x1bf9 (w (if ok then 1 else 0) :: tail) t
        [(64, wordBytes (w q))] st ss output frame → Safe bound (processRunner fork bound) Q frame) →
    KnownAny (codeWith imm) message 0x247f
      (batchArgs (w cfg.threshold) final proposal sig.size off tail)
      size [(64, wordBytes (w p))] state substate .empty e →
    Safe bound (processRunner fork bound) Q e := by
  intro cfg finish entry
  have loc := signatureAtSlice hs fit eq
  refine Safe.of_any (opBatchRoots hf (by omega) loc (by omega) lo hb hi hu) ?_ entry
  rintro frame ⟨q, sz, lower, upper, _, high, refused | ⟨r, mid, pr, next, first, second, roots⟩⟩
  · exact finish state substate .empty frame q sz false reads (by omega) (by omega) (by simp) refused
  have hn : next ≤ sig.size := second.2.2.1
  have hr : r < 2 ^ 256 := by rw [first.1]; exact beAt32_lt ..
  have hpr : pr < 2 ^ 256 := by rw [second.1]; exact beAt32_lt ..
  refine Safe.of_any (opBatchHashes hf (by simp [batchArgs]; omega)
    (by omega) (by omega) high) ?_ roots
  rintro before ⟨t, _, bound', hashed⟩
  rw [w_toNat hr, w_toNat hpr] at hashed
  refine Safe.of_any (opBatchSlice hf (by omega) hn (by omega)) ?_ hashed
  intro user args
  obtain ⟨fits, sliceEq⟩ := opBatchSuffix fit eq hn
  rw [← Recovery.size_slice (d := sig) (p := next) (Nat.le_refl sig.size)] at args
  refine opVerifyUserOp hf ready (by validator_dest) fits sliceEq hs (by omega)
    (by omega) bound' (by simp [batchArgs]; omega) reads ?_ args
  intro st ss output result free n ok same low large checked returned
  refine Safe.of_any opBatchReturn ?_ returned
  intro out done
  refine finish st ss output out free n ok same low large ?_ done
  intro yes
  have valid := checked yes
  simp only [hashForMode, ite_true, w, BitVec.ofNat_toNat] at valid
  exact ⟨r, mid, pr, next, first, second, valid⟩

end WeightedValidator
