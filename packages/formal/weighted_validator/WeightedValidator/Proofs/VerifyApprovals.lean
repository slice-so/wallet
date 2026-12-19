import WeightedValidator.Proofs.ApprovalLoop

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- All the writes in _approvalEnds fit below the new free pointer. -/
private theorem endsFit (i : Nat) (ends : List Nat) (facts : List (Nat × ByteArray))
    (h : ∀ x ∈ facts, x.1 + x.2.size ≤ 416 + 32 * i) :
    ∀ x ∈ writeEnds i ends facts, x.1 + x.2.size ≤ 416 + 32 * (i + ends.length) := by
  induction ends generalizing i facts with
  | nil => exact h
  | cons next rest ih =>
    rw [writeEnds, writeEndsAt, List.length_cons, show i + (rest.length + 1) = i + 1 + rest.length by omega]
    apply ih
    intro x hx
    rcases List.mem_cons.mp hx with rfl | old
    · simp only [size_wordBytes]; omega
    · have := h x old; omega

/-- From the first iteration of _verifySorted to its Boolean return, acceptance
requires Checked for the complete parse, starting with zero signer and weight. -/
theorem verifyApprovals {fork : Fork} {message : Message fork} {state start : TransactionState}
    {substate : Substate} {sig : ByteArray} {sender hash bound : Nat}
    {xs : List Approval} {ends : List Nat} {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hf : .shapella ≤ fork) (ready : PrecompileReady message start (toAddressMasked 1))
    (hd : message.data = messageCalldata sender hash sig) (hl : sig.size < 2 ^ 61)
    (parsed : Ends sig 0 xs ends) (positive : 0 < ends.length)
    (reads : ReadsAs state start) (d : U256) :
    let cfg := installed start message.currentTarget message.caller
    0 < cfg.threshold →
    (∀ st ss output frame q t (ok : Bool), ReadsAs st start → 128 ≤ q → q < 2 ^ 64 →
      (ok = true → Checked (verifierAnswers message start) d.toNat cfg 0 0 xs) →
      KnownAny (codeWith imm) message 0x223b
        [w (if ok then 1 else 0), d, w cfg.threshold, 0, w sig.size, w 132, w hash, w sender,
          w 0x435, w 0xf551e2ee] t [(64, wordBytes (w q))] st ss output frame →
        Safe bound (processRunner fork bound) Q frame) →
    KnownAny (codeWith imm) message 0x29e4
      (verifyStack message sig.size ends.length d (w hash) (w sender) (w cfg.threshold))
      (memSize 416 (416 + 32 * ends.length)) (writeEnds 0 ends (arrayFacts ends.length))
      state substate .empty e → Safe bound (processRunner fork bound) Q e := by
  intro cfg threshold finish entry
  let p := 416 + 32 * ends.length
  let allFacts := writeEnds 0 ends (arrayFacts ends.length)
  let facts := allFacts.filter (fun x => decide (128 ≤ x.1))
  have hc : (384, wordBytes (w ends.length)) ∈ facts :=
    List.mem_filter.mpr ⟨writeEnds_keep (by simp [arrayFacts]) _ _, by simp⟩
  have he : ∀ j (hj : j < ends.length), (416 + 32 * j, wordBytes (w ends[j])) ∈ facts := by
    intro j hj
    refine List.mem_filter.mpr ⟨?_, by simp; omega⟩
    simpa only [Nat.zero_add] using writeEnds_get (addr := 416) (arrayFacts ends.length) 0 ends j hj
  have hm : ∀ x ∈ facts, 128 ≤ x.1 ∧ x.1 + x.2.size ≤ p := by
    intro x hx
    obtain ⟨mem, lo⟩ := List.mem_filter.mp hx
    refine ⟨of_decide_eq_true lo, ?_⟩
    simpa only [Nat.zero_add] using endsFit 0 ends (arrayFacts ends.length)
      (by simp [arrayFacts, size_wordBytes]) x mem
  have small : memSize 416 p ≤ 2 ^ 62 + 0 * 2 ^ 18 := by
    have := parsed.spec.2.2
    exact memSize_le (by decide) (by unfold p; omega)
  refine approvalLoop (rd := .empty) (substate := substate) hf ready hd hl parsed hc he d
    [d, w cfg.threshold, 0, w sig.size, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
    (by simp) ends.length 0 0 p _ 0 0 positive (Nat.zero_add _) (by unfold p; omega)
    (le_memSize' 416 p) small hm reads threshold finish ?_
  obtain ⟨g, hk⟩ := entry
  refine ⟨g, hk.mono ?_⟩
  intro x hx
  rcases List.mem_cons.mp hx with rfl | old
  · exact writeEnds_keep List.mem_cons_self _ _
  · exact (List.mem_filter.mp old).1

end WeightedValidator
