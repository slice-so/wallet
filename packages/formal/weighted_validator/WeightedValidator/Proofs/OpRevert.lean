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

-- Both error selectors use the same four-byte range at separate program counters.
set_option maxHeartbeats 450000 in
/-- Invalid proposal ordering and a missing proposal weight both end in REVERT. -/
theorem opPriorRevert (hf : .shapella ≤ fork) (ht : tail.length ≤ 40)
    (hp : 128 ≤ p) (hb : p < 2 ^ 80) (badWeight : Bool) :
    Hoare fork (KnownAny (codeWith imm) message (if badWeight then 0x303f else 0x300d)
      tail size [(64, wordBytes (w p))] state substate rd) Failed := by
  suffices run : Hoare fork (KnownAny (codeWith imm) message (if badWeight then 0x303f else 0x300d)
      tail size [(64, wordBytes (w p))] state substate rd) (fun e => Failed e ∨ Failed e) by
    simpa only [or_self] using run
  refine any_of (cost := 100 + growth size (p + 32)) (fun _ _ h => h) ?_
  intro gas hg
  cases badWeight <;> simp only [Bool.false_eq_true, ite_false, ite_true]
  all_goals
    validator_step
    validator_step
    refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
      (List.mem_cons_self ..) (by omega)) ?_
    simp only [Nat.reduceAdd]
    validator_step
    validator_step
    refine Triple.seq (mstore_wGA (by omega) (by validator_code) (by validator_code) (by omega)) ?_
    ekeep
    validator_step
    validator_step
    validator_step
    refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
      (List.mem_cons_of_mem _ (List.mem_cons_self ..)) (by omega)) ?_
    simp only [Nat.reduceAdd]
    validator_step
    validator_step
    validator_step
    validator_step
    cnorm [Nat.add_comm 4 p, Nat.add_sub_cancel_left]
    intro evm h
    obtain ⟨after, hr, stop, -, err, -⟩ := revertGA (size := w 4) (Nat.le_trans (by decide) hf)
      (by validator_code) (by validator_code)
      (by rw [extendMemory_of_le (by
            rw [h.2.1, w_toNat (by omega : p < 2 ^ 256)]
            have := le_memSize' size (p + 32)
            change p + 4 ≤ _
            omega)]
          exact Nat.zero_le _) evm h.1
    exact ⟨after, hr, stop, by rw [err]; decide⟩

end WeightedValidator
