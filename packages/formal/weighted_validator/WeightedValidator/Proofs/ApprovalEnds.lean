import WeightedValidator.Proofs.ApprovalLength
import WeightedValidator.Proofs.Fill

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {sig : ByteArray} {sender hash pos count : Nat}

/-- The offset after approval i occupies word i after the array length. -/
def writeEndsAt (addr : Nat) : Nat → List Nat → List (Nat × ByteArray) → List (Nat × ByteArray)
  | _, [], facts => facts
  | i, next :: rest, facts =>
    writeEndsAt addr (i + 1) rest ((addr + 32 * i, wordBytes (w next)) :: facts)

abbrev writeEnds := writeEndsAt 416

variable {addr : Nat}

/-- The array header and earlier entries remain available after the rest of the writes. -/
theorem writeEnds_keep {facts : List (Nat × ByteArray)} {q : Nat × ByteArray}
    (h : q ∈ facts) (i : Nat) (ends : List Nat) : q ∈ writeEndsAt addr i ends facts := by
  induction ends generalizing i facts with
  | nil => exact h
  | cons next rest ih => exact ih (List.mem_cons_of_mem _ h) (i + 1)

/-- The word that _approval reads at index j holds the corresponding end offset. -/
theorem writeEnds_get (facts : List (Nat × ByteArray)) (i : Nat) (ends : List Nat)
    (j : Nat) (hj : j < ends.length) :
    (addr + 32 * (i + j), wordBytes (w ends[j])) ∈ writeEndsAt addr i ends facts := by
  induction ends generalizing i j facts with
  | nil => simp at hj
  | cons next rest ih =>
    cases j with
    | zero =>
      simp only [Nat.add_zero, List.getElem_cons_zero, writeEndsAt]
      exact writeEnds_keep (List.mem_cons_self ..) _ _
    | succ j =>
      simp only [List.getElem_cons_succ, writeEndsAt]
      rw [show i + j.succ = i + 1 + j by omega]
      exact ih _ (i + 1) j (by simp at hj; exact hj)

/-- The second pass writes the exact ends found by the count, at the caller's free pointer. -/
theorem fillLoop {base off size : Nat} {ret : U256} (hf : .shapella ≤ fork)
    (ho : off < 2 ^ 61)
    (hd : ∀ j k, j + k ≤ sig.size → beAt message.data (off + j) k = beAt sig j k)
    (hl : sig.size < 2 ^ 61) (tail : List U256) (ht : tail.length ≤ 32)
    (hbase : base < 2 ^ 64) (hs : base + 32 + 32 * count ≤ size) (hb : count < 2 ^ 61)
    {xs : List Approval} {ends : List Nat} (parsed : Ends sig pos xs ends)
    (i : Nat) (hi : i + ends.length = count) (facts : List (Nat × ByteArray))
    (hc : (base, wordBytes (w count)) ∈ facts)
    (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ base + 32 + 32 * i) :
    Hoare fork (KnownAny (codeWith imm) message 0x2ed7
      (fillStackAt base off ret sig.size count pos i tail) size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2ed7
        (fillStackAt base off ret sig.size count sig.size count tail)
        size (writeEndsAt (base + 32) i ends facts) state substate .empty e ∨ Failed e) := by
  induction parsed generalizing i facts with
  | done =>
    simp only [List.length_nil, Nat.add_zero] at hi
    subst i
    exact fun e h => ⟨e, .refl _, .inl h⟩
  | @more p next a rest ends ha hnext hrest ih =>
    have fit := hrest.spec.2.2
    rw [List.length_cons] at hi
    have hi' : i < count := by omega
    obtain ⟨n, spec, call⟩ := approvalLengthAt (imm := imm) (state := state) (substate := substate)
      (size := size) (facts := facts) (ret := 0x2eea)
      (tail := fillStackAt base off ret sig.size count p i tail) hf ho hd hl (by omega : p < sig.size)
      (.inr rfl) (by simp [fillStackAt]; omega)
    rcases spec with ⟨-, none⟩ | ⟨-, hn, _, some⟩
    · rw [none] at ha
      contradiction
    rw [ha] at some
    have he := (Prod.mk.inj (Option.some.inj some)).2
    subst next
    refine Hoare.any_seq (fillCall hi' hb (by omega : tail.length ≤ 37)) (Hoare.any_seq call ?_)
    refine Hoare.any_seq (fillIndex hbase hi' hb hn hl (by omega : tail.length ≤ 37) hc)
      (Hoare.any_seq (fillStore hbase hs hi' hb (by omega : tail.length ≤ 37) hm) ?_)
    refine ih (i + 1) (by omega) _ (List.mem_cons_of_mem _ hc) ?_
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · simp only [size_wordBytes]
      omega
    · have := hm q old
      omega

/-- On a nonempty signature _approvalEnds either leads to refusal or gives _verifySorted
a nonempty array containing the end of each approval in a complete parse. -/
theorem approvalEnds (hf : .shapella ≤ fork)
    (hd : message.data = messageCalldata sender hash sig)
    (hl : sig.size < 2 ^ 61) (hne : sig.size ≠ 0) (bound threshold : U256) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e33
      (w sig.size :: w 132 :: 0x29c8#256 :: parseTail message sig.size bound (w hash) (w sender) threshold)
      384 [(64, wordBytes 384#256)] state substate .empty)
      (fun e => (KnownAny (codeWith imm) message 0x223b
        [0, bound, threshold, 0, w sig.size, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
        416 [(64, wordBytes 416#256)] state substate .empty e ∨
        ∃ xs ends, Ends sig 0 xs ends ∧ Parsed sig 0 xs ∧ 0 < ends.length ∧
          416 + 32 * ends.length < 2 ^ 64 ∧
          KnownAny (codeWith imm) message 0x29e4
            (verifyStack message sig.size ends.length bound (w hash) (w sender) threshold)
            (memSize 416 (416 + 32 * ends.length)) (writeEnds 0 ends (arrayFacts ends.length))
            state substate .empty e) ∨ Failed e) := by
  refine Hoare.any_seq (countApprovals hf hd hl bound threshold) ?_
  rintro e (refusal | ⟨xs, ends, parsed, hk⟩)
  · exact ⟨e, .refl _, .inl (.inl refusal)⟩
  have hp : 0 < ends.length := by
    generalize h : 0 = p at parsed
    cases parsed with
    | done => exact False.elim (hne h.symm)
    | more => simp [← h]
  have hs := parsed.spec
  have hb : ends.length < 2 ^ 61 := by omega
  have hd' : message.data.size < 2 ^ 256 := by
    rw [hd]
    simp only [messageCalldata, ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
    have := padded_lt sig.size
    omega
  have ht : (parseTail message sig.size bound (w hash) (w sender) threshold).length ≤ 37 := by
    simp [parseTail]
  rw [Nat.zero_add] at hk
  have fill := fillLoop (imm := imm) (state := state) (substate := substate) (base := 384)
    (off := 132) (ret := 0x29c8#256) hf (by decide)
    (fun j k h => by rw [hd, signatureRead h]) hl
    (parseTail message sig.size bound (w hash) (w sender) threshold) (by simp [parseTail])
    (by decide) (le_memSize' 416 _) hb parsed 0 (Nat.zero_add _) (arrayFacts ends.length) (by simp [arrayFacts])
    (by simp [arrayFacts, size_wordBytes])
  obtain ⟨last, steps, ok | fail⟩ := Hoare.any_seq (allocateHead hp hb ht)
    (Hoare.any_seq (allocateCopy hf hp hb hd' ht) (Hoare.any_seq fill
      (fillDone hf hp hb (writeEnds_keep (by simp [arrayFacts]) _ _) _ _ _ _))) e hk
  · exact ⟨last, steps, .inl (.inr ⟨xs, ends, parsed, hs.1, hp, by omega, ok⟩)⟩
  · exact ⟨last, steps, .inr fail⟩

end WeightedValidator
