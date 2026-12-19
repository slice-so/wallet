import BytecodeLogic.Copies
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
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {base n : Nat}

-- The array loads, checked subtraction and allocation bound share one execution trace.
set_option maxHeartbeats 450000 in
/-- _approvalEnds returns a nonempty array. Its last entry is reserved for the final hash. -/
theorem opPriorCount (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hb : base < 2 ^ 64) (hn : n < 2 ^ 61)
    (hc : (base, wordBytes (w (n + 1))) ∈ facts) :
    Hoare fork (KnownAny (codeWith imm) message 0x2588 (w base :: 0 :: 0 :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x25cc
        (64#256 :: w n :: 0 :: 0 :: 0 :: 0 :: w base :: 0 :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 300) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  have hn' : sub 0 (w (n + 1)) ≠ 0 := by
    simp [sub]
    intro he
    have := congrArg BitVec.toNat he
    rw [w_toNat (by omega : n + 1 < 2 ^ 256)] at this
    change n + 1 = 0 at this
    omega
  validator_until 9612
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 9629
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 9676
  cnorm [Nat.add_sub_cancel]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The signer array follows the ends array. Both headers survive the free pointer update. -/
theorem opSignerHead (ht : tail.length ≤ 30) (hp : 128 ≤ p) (hb : p < 2 ^ 64)
    (hm : ∀ q ∈ facts, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ p) :
    Hoare fork (KnownAny (codeWith imm) message 0x25cc (64#256 :: w n :: tail)
      size ((64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x25dd (w n :: w p :: tail)
        (memSize size (p + 32))
        ((64, wordBytes (w (p + 32 + 32 * n))) :: (p, wordBytes (w n)) :: facts)
        state substate rd e ∨ Failed e) := by
  refine any_of (cost := 100 + growth size (p + 32)) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
    (List.mem_cons_self ..) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 9680
  refine Triple.seq (mstore_wGA (by omega) (by validator_code) (by validator_code) (by omega)) ?_
  rw [keep_all_apart (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact .inl (by simp [size_wordBytes]; omega)
    · exact .inl (hm q old).2)]
  simp only [Nat.reduceAdd]
  validator_until 9692
  have hmul : mul 32#256 (w n) = w (32 * n) := (BitVec.ofNat_mul ..).symm
  cnorm [hmul]
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by have := le_memSize' size (p + 32); change 64 + 32 ≤ _; omega) (by omega)) ?_
  rw [show (64#256).toNat = 64 by rfl]
  ekeep
  rw [keep_all_apart (fun q h => .inr (hm q h).1)]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The compiler omits CALLDATACOPY when the final approval is the only one. -/
theorem opSignerCopy (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hp : p < 2 ^ 64) (hn : n < 2 ^ 61) (hs : p + 32 ≤ size)
    (hd : message.data.size < 2 ^ 256)
    (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ p + 32) :
    Hoare fork (KnownAny (codeWith imm) message 0x25dd (w n :: w p :: 0 :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x25f7 (0 :: w p :: tail)
        (memSize size (p + 32 + 32 * n)) facts state substate rd e ∨ Failed e) := by
  rcases Nat.eq_zero_or_pos n with rfl | pos
  · rw [Nat.mul_zero, Nat.add_zero, memSize_of_le hs]
    refine any_of (cost := 60) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
    validator_until 9719
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  refine any_of (cost := 130 + 3 * wordCount (32 * n) + growth size (p + 32 + 32 * n))
    (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  parse_until 9710
  have hm' : mul (w n) 32#256 = w (32 * n) := by
    rw [Nat.mul_comm]
    exact (BitVec.ofNat_mul ..).symm
  cnorm [hm', Nat.add_comm 32 p]
  refine Triple.seq (calldatacopy_wGA (start := p + 32) (len := 32 * n) (by omega)
    (by omega) hd (by omega) (by validator_code) (by validator_code) (by omega)) ?_
  rw [keep_all_apart (fun q h => .inl (hm q h))]
  simp only [wordCount, ceil32, WORD_BYTES, Nat.add_assoc] at hg ⊢
  simp only [Nat.reduceAdd]
  validator_until 9719
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq => List.mem_cons_of_mem _ hq⟩

end WeightedValidator
