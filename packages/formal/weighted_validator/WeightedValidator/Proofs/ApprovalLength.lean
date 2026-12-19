import WeightedValidator.Proofs.KeySize

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size : Nat} {facts : List (Nat × ByteArray)}
  {sig : ByteArray} {pos ret sender hash : Nat} {tail : List U256}

private theorem keyResult (hk : (byteAtOrZero sig pos).toNat = 1) :
    let n := beAt sig (pos + 1) 2
    let m := beAt sig (pos + 3 + n) 2
    LengthResult sig pos (if 20 < n ∧ pos + (n + 5 + m) ≤ sig.size then n + 5 + m else 0) := by
  intro n m
  have he : pos + 3 + n + 2 + m = pos + (n + 5 + m) := by omega
  by_cases h : 20 < n ∧ pos + (n + 5 + m) ≤ sig.size
  · rw [ite_eq_left h]
    refine .inr ⟨by omega, h.2, .key (slice sig (pos + 3) (pos + 3 + n))
      (slice sig (pos + 3 + n + 2) (pos + 3 + n + 2 + m)), ?_⟩
    unfold nextApproval
    rw [hk]
    simp only [n, m] at he h ⊢
    simp [he, h]
  · rw [ite_eq_right h]
    refine .inl ⟨rfl, ?_⟩
    unfold nextApproval
    rw [hk]
    simp only [n, m] at he h
    simp [he, h]

/-- At either call site _approvalLength returns zero exactly on a failed parse, or the
distance to the next approval. No memory, storage or substate changes. -/
theorem approvalLengthAt {off : Nat} (hf : .shapella ≤ fork)
    (ho : off < 2 ^ 61)
    (hd : ∀ j k, j + k ≤ sig.size → beAt message.data (off + j) k = beAt sig j k)
    (hl : sig.size < 2 ^ 61) (hp : pos < sig.size)
    (hr : ret = 0x2e4c ∨ ret = 0x2eea) (ht : tail.length ≤ 42) :
    ∃ n, LengthResult sig pos n ∧
      Hoare fork (KnownAny (codeWith imm) message 0x3071 (w pos :: w sig.size :: w off :: w ret :: tail)
        size facts state substate .empty)
        (fun e => KnownAny (codeWith imm) message ret (w n :: tail) size facts state substate .empty e ∨ Failed e) := by
  have kind := approvalKind (imm := imm) (state := state) (substate := substate) (size := size) (facts := facts)
    hf ho hd hp hl (w ret :: tail) (by simp; omega)
  by_cases hw : (byteAtOrZero sig pos).toNat = 0
  · rw [hw] at kind
    refine ⟨if pos + 66 ≤ sig.size then 66 else 0, ?_,
      Hoare.any_seq kind (Hoare.any_seq (walletLength hf hl ht) (lengthReturn hr _))⟩
    by_cases h : pos + 66 ≤ sig.size
    · rw [ite_eq_left h]
      exact .inr ⟨by decide, h, .wallet (slice sig (pos + 1) (pos + 66)), by simp [nextApproval, hw, h]⟩
    · rw [ite_eq_right h]
      exact .inl ⟨rfl, by simp [nextApproval, hw, h]⟩
  by_cases hk : (byteAtOrZero sig pos).toNat = 1
  · rw [hk] at kind
    let n := beAt sig (pos + 1) 2
    let m := beAt sig (pos + 3 + n) 2
    have hn : n < 65536 := beAt_lt _ _ 2
    have hm : m < 65536 := beAt_lt _ _ 2
    refine ⟨_, keyResult hk, Hoare.any_seq kind (Hoare.any_seq (keyHeader hf hl ht) ?_)⟩
    by_cases h : pos + 3 ≤ sig.size
    · rw [ite_eq_left h]
      refine Hoare.any_seq (signerLength hf ho hd h hl ht)
        (Hoare.any_seq (keyOffset hf hn ht) (Hoare.any_seq (keyFits hf hl hn ht) ?_))
      by_cases fit : 20 < n ∧ pos + (n + 5) ≤ sig.size
      · rw [ite_eq_left fit]
        refine Hoare.any_seq (signatureLength hf ho hd fit.2 hl ht)
          (Hoare.any_seq (keyEnd hf hl hn hm ht) ?_)
        simp only [show 20 < beAt sig (pos + 1) 2 from fit.1, true_and]
        exact keyReturn hr _
      · rw [ite_eq_right fit, ite_eq_right (show ¬(20 < n ∧ pos + (n + 5 + m) ≤ sig.size) by omega)]
        exact lengthReturn hr 0
    · rw [ite_eq_right h, ite_eq_right (show ¬(20 < n ∧ pos + (n + 5 + m) ≤ sig.size) by omega)]
      exact lengthReturn hr 0
  · have hb : (byteAtOrZero sig pos).toNat < 256 := UInt8.toNat_lt _
    refine ⟨0, .inl ⟨rfl, ?_⟩, Hoare.any_seq kind
      (Hoare.any_seq (unknownLength hf hb (by omega) ht) (lengthReturn hr 0))⟩
    unfold nextApproval
    split <;> first | rfl | contradiction

/-- At either call site _approvalLength returns zero exactly on a failed parse, or the
distance to the next approval. No memory, storage or substate changes. -/
theorem approvalLength (hf : .shapella ≤ fork)
    (hd : message.data = messageCalldata sender hash sig)
    (hl : sig.size < 2 ^ 61) (hp : pos < sig.size)
    (hr : ret = 0x2e4c ∨ ret = 0x2eea) (ht : tail.length ≤ 42) :
    ∃ n, LengthResult sig pos n ∧
      Hoare fork (KnownAny (codeWith imm) message 0x3071 (w pos :: w sig.size :: w 132 :: w ret :: tail)
        size facts state substate .empty)
        (fun e => KnownAny (codeWith imm) message ret (w n :: tail) size facts state substate .empty e ∨ Failed e) := by
  refine approvalLengthAt (off := 132) hf (by decide) ?_ hl hp hr ht
  intro j k h
  rw [hd, signatureRead h]

def CountResult (message : Message fork) (state : State.TransactionState) (substate : Substate)
    (sig : ByteArray) (bound hash sender threshold : U256) (pos count : Nat) (e : Evm fork Nat) :=
  KnownAny (codeWith imm) message 0x223b
    [0, bound, threshold, 0, w sig.size, w 132, hash, sender, w 0x435, w 0xf551e2ee]
    416 [(64, wordBytes 416#256)] state substate .empty e ∨
  ∃ xs ends, Ends sig pos xs ends ∧ KnownAny (codeWith imm) message 0x2e8d
    (countStack sig.size sig.size (count + ends.length)
      (parseTail message sig.size bound hash sender threshold))
    384 [(64, wordBytes 384#256)] state substate .empty e

/-- The counting pass shares its byte reads and cursor invariant across both callers.
The caller supplies the continuation for a malformed approval. -/
theorem countLoop {off : Nat} {ret : U256} {refusal : Evm fork Nat → Prop}
    (hf : .shapella ≤ fork) (ho : off < 2 ^ 61)
    (hd : ∀ j k, j + k ≤ sig.size → beAt message.data (off + j) k = beAt sig j k)
    (hl : sig.size < 2 ^ 61) (tail : List U256) (ht : tail.length ≤ 32)
    (reject : ∀ pos count, Hoare fork (KnownAny (codeWith imm) message 0x2e4c
      (0 :: 0 :: countStackAt off ret sig.size pos count tail) size facts state substate .empty)
      (fun e => refusal e ∨ Failed e))
    (pos count : Nat) (hp : pos ≤ sig.size) (hc : count ≤ pos) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e38
      (countStackAt off ret sig.size pos count tail) size facts state substate .empty)
      (fun e => (refusal e ∨ ∃ xs ends, Ends sig pos xs ends ∧
        KnownAny (codeWith imm) message 0x2e8d
          (countStackAt off ret sig.size sig.size (count + ends.length) tail)
          size facts state substate .empty e) ∨ Failed e) := by
  have room : tail.length ≤ 37 := by omega
  rcases Nat.eq_or_lt_of_le hp with rfl | lt
  · intro e he
    obtain ⟨last, steps, ok | fail⟩ := countDone hl tail room e he
    · exact ⟨last, steps, .inl (.inr ⟨[], [], .done, ok⟩)⟩
    · exact ⟨last, steps, .inr fail⟩
  obtain ⟨n, spec, call⟩ := approvalLengthAt (imm := imm) (state := state) (substate := substate)
    (size := size) (facts := facts) (ret := 0x2e4c)
    (tail := 0 :: countStackAt off ret sig.size pos count tail) hf ho hd hl lt
    (.inl rfl) (by simp [countStackAt]; omega)
  refine Hoare.any_seq (countCall hf lt hl tail room) (Hoare.any_seq call ?_)
  rcases spec with ⟨rfl, -⟩ | ⟨hn, fit, a, ha⟩
  · intro e he
    obtain ⟨last, steps, ok | fail⟩ := reject pos count e he
    · exact ⟨last, steps, .inl (.inl ok)⟩
    · exact ⟨last, steps, .inr fail⟩
  refine Hoare.any_seq (countAdvance hf (by omega) fit hc hl tail room) ?_
  intro e he
  obtain ⟨last, steps, (refusal | ⟨xs, ends, parsed, ok⟩) | fail⟩ :=
    countLoop hf ho hd hl tail ht reject (pos + n) (count + 1) fit (by omega) e he
  · exact ⟨last, steps, .inl (.inl refusal)⟩
  · refine ⟨last, steps, .inl (.inr ⟨a :: xs, (pos + n) :: ends, .more ha (by omega) parsed, ?_⟩)⟩
    rw [List.length_cons, show count + (ends.length + 1) = count + 1 + ends.length by omega]
    exact ok
  · exact ⟨last, steps, .inr fail⟩
termination_by sig.size - pos

/-- From _approvalEnds to the allocation of a counted array or the refusal of malformed input. -/
theorem countApprovals (hf : .shapella ≤ fork)
    (hd : message.data = messageCalldata sender hash sig)
    (hl : sig.size < 2 ^ 61) (bound threshold : U256) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e33
      (w sig.size :: w 132 :: 0x29c8#256 :: parseTail message sig.size bound (w hash) (w sender) threshold)
      384 [(64, wordBytes 384#256)] state substate .empty)
      (fun e => CountResult (imm := imm) message state substate sig bound (w hash) (w sender) threshold 0 0 e ∨ Failed e) := by
  unfold CountResult
  refine Hoare.any_seq (countStart hf _ _ (by simp [parseTail]))
    (countLoop hf (by decide) ?_ hl _ (by simp)
      (fun pos count => countReject hf sig.size pos count bound (w hash) (w sender) threshold)
      0 0 (Nat.zero_le _) (Nat.le_refl _))
  intro j k h
  rw [hd, signatureRead h]

end WeightedValidator
