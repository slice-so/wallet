import WeightedValidator.Proofs.SignerEntry
import WeightedValidator.Proofs.OpEndsArray
import WeightedValidator.Proofs.OpReject
import WeightedValidator.Proofs.ApprovalEnds
import WeightedValidator.Proofs.OpSignature
import WeightedValidator.Proofs.OpSigners

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p off : Nat}
  {tail : List U256} {sig : ByteArray}

/-- The same in-bounds calldata slice supplies the parser and the recovery calls. -/
theorem signatureAtSlice (hd : message.data.size < 2 ^ 61)
    (fit : off + sig.size ≤ message.data.size)
    (sliceEq : slice message.data off (off + sig.size) = sig) :
    SignatureAt message.data sig off := by
  have read : ∀ j k, j + k ≤ sig.size → beAt message.data (off + j) k = beAt sig j k := by
    intro j k h
    exact (beAt_slice (d := message.data) (p := off) (q := off + sig.size)
      (j := j) (k := k) (by omega)).symm.trans (congrArg (fun bytes => beAt bytes j k) sliceEq)
  exact ⟨by omega, fit, read⟩

/-- For a signature slice, _approvalEnds either returns an empty array or stores
each end offset of a complete parse. Both cases return to _verifyUserOp. -/
theorem opApprovalEnds (hf : .shapella ≤ fork) (ht : tail.length ≤ 25)
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) (hd : message.data.size < 2 ^ 61)
    (fit : off + sig.size ≤ message.data.size)
    (sliceEq : slice message.data off (off + sig.size) = sig) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e33
      (w sig.size :: w off :: w 0x2588 :: tail) size [(64, wordBytes (w p))] state substate .empty)
      (fun e => (∃ xs ends, (ends = [] ∨ Ends sig 0 xs ends) ∧
        KnownAny (codeWith imm) message 0x2588 (w p :: tail)
          (memSize (memSize size (p + 32)) (p + 32 + 32 * ends.length))
          (writeEndsAt (p + 32) 0 ends (opEndsFacts p ends.length)) state substate .empty e) ∨ Failed e) := by
  have read := (signatureAtSlice hd fit sliceEq).read
  have ho : off < 2 ^ 61 := by omega
  have hl : sig.size < 2 ^ 61 := by omega
  refine Hoare.any_seq (countStart hf _ tail (by omega))
    (Hoare.any_seq (countLoop hf ho read hl tail ht
      (fun pos count => opMalformed (pos := pos) (count := count) hf ht hp hb)
      0 0 (Nat.zero_le _) (Nat.le_refl _)) ?_)
  rintro e (bad | ⟨xs, ends, parsed, ok⟩)
  · refine ⟨e, .refl _, .inl ⟨[], [], .inl rfl, ?_⟩⟩
    simp only [List.length_nil, Nat.mul_zero, Nat.add_zero, memSize_le_self (Nat.le_refl _)]
    exact bad
  have hn : ends.length < 2 ^ 61 := by have := parsed.spec.2.2; omega
  rw [Nat.zero_add] at ok
  have fill := fillLoop (imm := imm) (state := state) (substate := substate)
    (base := p) (ret := w 0x2588) hf ho read hl tail ht hb
    (le_memSize' (memSize size (p + 32)) _) hn parsed 0 (Nat.zero_add _) (opEndsFacts p ends.length)
    (by simp [opEndsFacts]) (by simp [opEndsFacts, size_wordBytes]; omega)
  obtain ⟨last, steps, result | fail⟩ := Hoare.any_seq (opEndsHead ht hp hb hn)
    (Hoare.any_seq (opEndsCopy hf ht hp hb hn (le_memSize' ..) (by omega))
      (Hoare.any_seq fill (opEndsReturn ht hn))) e ok
  · exact ⟨last, steps, .inl ⟨xs, ends, .inr parsed, result⟩⟩
  · exact ⟨last, steps, .inr fail⟩

/-- For canonical operation calldata the parser returns false or enters the prior loop
with both arrays, every end offset and an empty signer prefix. -/
theorem opParseToLoop {op : PackedUserOperation} {hash : Nat}
    {threshold final proposal account cfg ret : U256}
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 15)
    (hp : 128 ≤ p) (hb : p ≤ 736) (hd : message.data = opCalldata op hash)
    (hs : message.data.size < 2 ^ 61)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    let args := threshold :: w op.signature.size :: w (100 + opSignatureOffset op) ::
      final :: proposal :: account :: cfg :: ret :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x2e33
      (w op.signature.size :: w (100 + opSignatureOffset op) :: w 0x2588 :: 0 :: 0 :: args)
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => (KnownAny (codeWith imm) message ret.toNat (0 :: tail)
        (memSize size (p + 32)) [(64, wordBytes (w (p + 32)))] state substate .empty e ∨
        ∃ xs ends n facts, Ends op.signature 0 xs ends ∧ ends.length = n + 1 ∧
          let ptr := p + 32 + 32 * ends.length
          let free := ptr + 32 + 32 * n
          let t := memSize (memSize size (p + 32)) ptr
          (p, wordBytes (w ends.length)) ∈ facts ∧
          (∀ j (h : j < ends.length), (p + 32 + 32 * j, wordBytes (w ends[j])) ∈ facts) ∧
          (∀ q ∈ facts, 128 ≤ q.1 ∧ q.1 + q.2.size ≤ ptr) ∧
          KnownAny (codeWith imm) message 0x25f7
            (0 :: w ptr :: 0 :: 0 :: 0 :: w p :: 0 :: args)
            (memSize (memSize t (ptr + 32)) free)
            ((64, wordBytes (w free)) :: (ptr, wordBytes (w n)) :: facts)
            state substate .empty e) ∨ Failed e) := by
  intro args
  have loc := opSignature op hash (hd ▸ hs)
  rw [← hd] at loc
  obtain ⟨-, -, fit, eq⟩ := loc
  refine Hoare.any_seq (opApprovalEnds hf (by simp [args]; omega) hp (by omega) hs fit eq) ?_
  rintro e ⟨xs, ends, parsed, frame⟩
  by_cases empty : ends = []
  · subst ends
    simp only [List.length_nil, Nat.mul_zero, Nat.add_zero, memSize_le_self (Nat.le_refl _),
      writeEndsAt, opEndsFacts] at frame
    obtain ⟨z, steps, ⟨gas, done⟩ | fail⟩ := opNoApprovals (p := p) hf (by omega) (by omega)
      (by simp) hj e frame
    · exact ⟨z, steps, .inl (.inl ⟨gas, done.mono (by simp)⟩)⟩
    · exact ⟨z, steps, .inr fail⟩
  have good := parsed.resolve_left empty
  have pos := List.length_pos_iff.mpr empty
  let n := ends.length - 1
  have count : ends.length = n + 1 := by unfold n; omega
  let ptr := p + 32 + 32 * ends.length
  let allFacts := writeEndsAt (p + 32) 0 ends (opEndsFacts p ends.length)
  let facts := allFacts.filter (fun x => decide (128 ≤ x.1 ∧ x.1 + x.2.size ≤ ptr))
  have hc : (p, wordBytes (w ends.length)) ∈ facts := by
    refine List.mem_filter.mpr ⟨writeEnds_keep (by simp [opEndsFacts]) _ _, ?_⟩
    simp [ptr, size_wordBytes, hp]
  have entries : ∀ j (h : j < ends.length), (p + 32 + 32 * j, wordBytes (w ends[j])) ∈ facts := by
    intro j h
    refine List.mem_filter.mpr ⟨?_, by simp [ptr, size_wordBytes]; omega⟩
    simpa only [Nat.zero_add] using writeEnds_get (addr := p + 32) (opEndsFacts p ends.length) 0 ends j h
  have hm : ∀ q ∈ facts, 128 ≤ q.1 ∧ q.1 + q.2.size ≤ ptr :=
    fun q h => of_decide_eq_true (List.mem_filter.mp h).2
  obtain ⟨gas, known⟩ := frame
  have input := known.mono (fewer := (64, wordBytes (w ptr)) :: facts) (by
    intro x hx
    rcases List.mem_cons.mp hx with rfl | old
    · exact writeEnds_keep List.mem_cons_self _ _
    · exact (List.mem_filter.mp old).1)
  obtain ⟨z, steps, ok | fail⟩ := opAllocateSigners (tail := args) hf (by simp [args]; omega)
    good count (by omega) hs hp hb hc hm e ⟨gas, input⟩
  · exact ⟨z, steps, .inl (.inr ⟨xs, ends, n, facts, good, count, hc, entries, hm, ok⟩)⟩
  · exact ⟨z, steps, .inr fail⟩

end WeightedValidator
