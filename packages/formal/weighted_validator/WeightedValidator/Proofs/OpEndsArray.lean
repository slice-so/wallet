import BytecodeLogic.Copies
import WeightedValidator.Proofs.Fill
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
  {off len : Nat}

def opEndsFacts (p n : Nat) :=
  [(64, wordBytes (w (p + 32 + 32 * n))), (p, wordBytes (w n))]

-- The count bound and both stores share a variable expansion charge.
set_option maxHeartbeats 400000 in
theorem opEndsHead (ht : tail.length ≤ 32) (hp : 128 ≤ p) (hb : p < 2 ^ 64)
    (hn : n < 2 ^ 61) :
    let stack := countStackAt off (w 0x2588) len len n tail
    Hoare fork (KnownAny (codeWith imm) message 0x2e8d stack
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2eba (w n :: w p :: stack)
        (memSize size (p + 32)) (opEndsFacts p n) state substate .empty e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 180 + growth size (p + 32)) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  simp only [stack, countStackAt, List.cons_append, List.nil_append, opEndsFacts]
  parse_until 11945
  refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
    (List.mem_cons_self ..) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 11949
  refine Triple.seq (mstore_wGA (by omega) (by validator_code) (by validator_code) (by omega)) ?_
  ekeep
  validator_until 11961
  have hmul : mul 32#256 (w n) = w (32 * n) := (BitVec.ofNat_mul ..).symm
  cnorm [hmul]
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by have := le_memSize' size (p + 32); change 64 + 32 ≤ _; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  ekeep
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- Initialize the ends array, skipping the zero fill when there are no approvals. -/
theorem opEndsCopy (hf : .shapella ≤ fork) (ht : tail.length ≤ 32)
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) (hn : n < 2 ^ 61) (hs : p + 32 ≤ size)
    (hd : message.data.size < 2 ^ 256) :
    Hoare fork (KnownAny (codeWith imm) message 0x2eba
      (w n :: w p :: countStackAt off (w 0x2588) len len n tail)
      size (opEndsFacts p n) state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2ed7
        (fillStackAt p off (w 0x2588) len n 0 0 tail)
        (memSize size (p + 32 + 32 * n)) (opEndsFacts p n) state substate .empty e ∨ Failed e) := by
  simp only [countStackAt, List.cons_append, List.nil_append, fillStackAt, opEndsFacts]
  rcases Nat.eq_zero_or_pos n with rfl | pos
  · rw [Nat.mul_zero, Nat.add_zero, memSize_of_le hs]
    refine any_of (cost := 80) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
    validator_until 11991
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  refine any_of (cost := 150 + 3 * wordCount (32 * n) + growth size (p + 32 + 32 * n))
    (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  parse_until 11979
  have hm : mul (w n) 32#256 = w (32 * n) := by
    rw [Nat.mul_comm]
    exact (BitVec.ofNat_mul ..).symm
  cnorm [hm, Nat.add_comm 32 p]
  refine Triple.seq (calldatacopy_wGA (start := p + 32) (len := 32 * n) (by omega)
    (by omega) hd (by omega) (by validator_code) (by validator_code) (by omega)) ?_
  ekeep
  simp only [wordCount, ceil32, WORD_BYTES, Nat.add_assoc] at hg ⊢
  validator_until 11991
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq => List.mem_cons_of_mem _ hq⟩

theorem opEndsReturn (ht : tail.length ≤ 32) (hn : n < 2 ^ 61) :
    Hoare fork (KnownAny (codeWith imm) message 0x2ed7
      (fillStackAt p off (w 0x2588) len n len n tail) size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2588 (w p :: tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 90) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold fillStackAt
  parse_until 12068
  validator_step
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
