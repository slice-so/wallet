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
  {i : Nat} {signers prev old total threshold len start final proposal account cfg : U256}

/-- The loop guard compares the index to the number of approvals less one. -/
theorem opLoopGuard (ht : tail.length ≤ 30) (hb : base < 2 ^ 64)
    (hn : n < 2 ^ 61) (hi : i ≤ n) (hc : (base, wordBytes (w (n + 1))) ∈ facts) :
    let stack := w i :: signers :: prev :: old :: total :: w base :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x25f7 stack size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message (if i < n then 0x260d else 0x271b)
        stack size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 180) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold stack
  validator_until 9723
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 9733
  cnorm [Nat.add_sub_cancel]
  by_cases lt : i < n
  · rw [ite_eq_left lt]
    parse_until 9741
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · rw [ite_eq_right lt]
    parse_until 10011
    exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- A prior approval uses the proposal digest and returns from recovery to 0x2623. -/
theorem opPriorCall (ht : tail.length ≤ 20) :
    let stack := w i :: signers :: prev :: old :: total :: w base :: 0 :: threshold ::
      len :: start :: final :: proposal :: account :: cfg :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x260d stack size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2f25
        (w i :: w base :: len :: start :: w 0x261e :: proposal :: account :: cfg ::
          w 0x2623 :: stack) size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 70) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold stack
  validator_until 12069
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The last approval uses the final digest and the final index, including index zero. -/
theorem opLastCall (ht : tail.length ≤ 20) (hb : base < 2 ^ 64)
    (hn : n < 2 ^ 61) (hc : (base, wordBytes (w (n + 1))) ∈ facts) :
    let stack := signers :: prev :: old :: total :: w base :: 0 :: threshold ::
      len :: start :: final :: proposal :: account :: cfg :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x271b (w n :: stack) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2f25
        (w n :: w base :: len :: start :: w 0x261e :: final :: account :: cfg ::
          w 0x273b :: stack) size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold stack
  validator_until 10028
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 12069
  cnorm [Nat.add_sub_cancel]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
