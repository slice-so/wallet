import WeightedValidator.Proofs.Count
import BytecodeLogic.SlotWords
import BytecodeLogic.Writes

namespace WeightedValidator

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p : Nat}

variable {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {weight prev id : U256} {i count next : Nat}

private def scanStack (i : Nat) (found weight : U256) (p : Nat) (prev id : U256)
    (tail : List U256) :=
  w i :: found :: weight :: w p :: prev :: id :: tail

-- The two array bounds checks and the indexed load use the same cursor.
set_option maxHeartbeats 450000 in
private theorem scanRead (ht : tail.length ≤ 30) (hp : p < 2 ^ 64)
    (hb : count < 2 ^ 61) (hi : i < count) (hc : (p, wordBytes (w count)) ∈ facts)
    (hn : (p + 32 + 32 * i, wordBytes (w next)) ∈ facts) (ha : next < 2 ^ 160) :
    Hoare fork (KnownAny (codeWith imm) message 0x27c4 (scanStack i 0 weight p prev id tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2816
        (sub (w next) (w (id.toNat % 2 ^ 160)) :: scanStack i 0 weight p prev id tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold scanStack
  validator_until 10182
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 10216
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 10238
  have hm : mul 32#256 (w i) = w (32 * i) := (BitVec.ofNat_mul ..).symm
  cnorm [hm]
  refine Triple.seq (mload_wGA (word := w next) (by omega) (by validator_code)
    (by validator_code) ?_ (by omega)) ?_
  · rw [show 32 + 32 * i + p = p + 32 + 32 * i by omega]; exact hn
  simp only [Nat.reduceAdd]
  validator_until 10262
  rw [slotMask _ (n := 160) (by decide), slotMask _ (n := 160) (by decide),
    w_toNat (by omega : next < 2 ^ 256), Nat.mod_eq_of_lt ha]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- Starting at index i, _verifyUserOp finds the final signer exactly when its low
160 bits occur in the remaining entries of proposalSigners. -/
theorem opDuplicateScan (ht : tail.length ≤ 30) (hp : p < 2 ^ 64)
    (hb : count < 2 ^ 61) (hc : (p, wordBytes (w count)) ∈ facts)
    (ids : List Nat) (hi : i + ids.length = count)
    (entries : ∀ j (hj : j < ids.length), ids[j] < 2 ^ 160 ∧
      (p + 32 + 32 * (i + j), wordBytes (w ids[j])) ∈ facts) :
    Hoare fork (KnownAny (codeWith imm) message 0x27c4
      (w i :: 0 :: weight :: w p :: prev :: id :: tail) size facts state substate rd)
      (fun e => (∃ j, KnownAny (codeWith imm) message 0x282a
        (w j :: w (if id.toNat % 2 ^ 160 ∈ ids then 1 else 0) :: weight :: w p :: prev :: id :: tail)
        size facts state substate rd e) ∨ Failed e) := by
  induction ids generalizing i with
  | nil =>
    simp only [List.length_nil, Nat.add_zero] at hi
    subst i
    simp only [List.not_mem_nil, ite_false]
    refine any_of (cost := 100) (fun _ _ ⟨j, h⟩ => ⟨j, KnownAny.of_addGas h⟩) ?_
    intro gas hg
    validator_until 10182
    refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
    simp only [Nat.reduceAdd]
    parse_until 10282
    exact Triple.of_imp fun _ h => ⟨count, _, h⟩
  | cons a rest ih =>
    rw [List.length_cons] at hi
    obtain ⟨ha, hn⟩ := entries 0 (by simp)
    simp only [List.getElem_cons_zero, Nat.add_zero] at ha hn
    refine Hoare.any_seq (scanRead ht hp hb (by omega) hc hn ha) ?_
    unfold scanStack
    by_cases same : id.toNat % 2 ^ 160 = a
    · simp only [same, List.mem_cons, true_or, ite_true]
      refine any_of (cost := 100) (fun _ _ ⟨j, h⟩ => ⟨j, KnownAny.of_addGas h⟩) ?_
      intro gas hg
      rw [show sub (w a) (w a) = 0 by simp [sub]]
      validator_until 10282
      exact Triple.of_imp fun _ h => ⟨i, _, h⟩
    simp only [List.mem_cons, same, false_or]
    refine Hoare.any_seq ?_ (ih (i := i + 1) (by omega) ?_)
    · refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
      intro gas hg
      have ne : sub (w a) (w (id.toNat % 2 ^ 160)) ≠ 0 := by
        intro eq
        have add := congrArg (fun x => x + w (id.toNat % 2 ^ 160)) eq
        simp only [sub, BitVec.sub_add_cancel] at add
        rw [show (0 : U256) + w (id.toNat % 2 ^ 160) = w (id.toNat % 2 ^ 160) from BitVec.zero_add _] at add
        have h := congrArg BitVec.toNat add
        rw [w_toNat (by omega), w_toNat (by omega)] at h
        exact same h.symm
      validator_until 10180
      cnorm [Nat.add_comm 1 i]
      exact Triple.of_imp fun _ h => ⟨_, h⟩
    · intro j hj
      rw [show i + 1 + j = i + (j + 1) by omega]
      exact entries (j + 1) (by simp; omega)

end WeightedValidator
