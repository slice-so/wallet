import WeightedValidator.Proofs.ConfigPack
import WeightedValidator.Proofs.ConfigHash

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {h : U256} {q : Nat} {tail : List U256}
  {valid : Prop} {effect : TransactionState → Prop}

-- Each branch runs through its own error selector and REVERT.
set_option maxHeartbeats 1500000 in
theorem checkThreshold (hf : .shapella ≤ fork) (hq : q < 2 ^ 24) (hg : 370000 ≤ gas)
    (ht : tail.length ≤ 5) (bad : valid → 0 < q ∧ q ≤ total h)
    (next : ∀ g, 369000 ≤ g → 0 < q → q ≤ total h →
      HoareG fork (Known (codeWith imm) message 0x1cda (256#256 :: w q :: tail)
        384 (configMem h) g s ss .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message 0x1c53 (256#256 :: 0 :: w q :: tail)
      384 (configMem h) gas s ss .empty) (Result valid effect) := by
  unfold configMem
  cfg_to 0x1c61
  rw [mask24 hq, greaterThan_w_zero (by omega)]
  by_cases positive : 0 < q
  · rw [ite_eq_left positive]
    cfg_to 0x1ca8
    have hs := totalBound h
    rw [mask24 hq, mask24 hs, greaterThan_w (by omega) (by omega)]
    by_cases ok : q ≤ total h
    · rw [ite_eq_right (Nat.not_lt.mpr ok)]
      cfg_to 0x1cda
      exact next _ (by omega) positive ok
    · rw [ite_eq_left (Nat.lt_of_not_le ok)]
      cfg_to 0x1cd9
      exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => ok (bad v).2)
  · rw [ite_eq_right positive]
    cfg_to 0x1c92
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => positive (bad v).1)

-- The optimizer merges all four assignments to the packed header into one SSTORE.
set_option maxHeartbeats 2900000 in
theorem storeThreshold {Q : Evm fork Nat → Prop} (hf : .shapella ≤ fork)
    (can : CanStore message s) (hq : q < 2 ^ 24) (hg : 369000 ≤ gas) (ht : tail.length ≤ 5)
    (next : ∀ t u g, 255000 ≤ g →
      SlotUpdate s t message.currentTarget (slot message.caller 0)
        (header (read s message.currentTarget (slot message.caller 0))
          (total h) q (firstOwner h) (count h)) →
      HoareG fork (Known (codeWith imm) message 0x1dd5 (256#256 :: w q :: tail)
        384 (editMem 384 (w (total h)) (w q)) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x1cda (256#256 :: w q :: tail)
      384 (configMem h) gas s ss .empty) Q := by
  unfold configMem
  cfg_to 0x1cfc
  refine loadThen (cost := 366000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x1dd4
  rw [mask24r hq, mask24 hq, mask24 (totalBound h), mask160 (firstBound h), mask16 (countBound h)]
  have pack := packHeader (len := count h) (read s message.currentTarget (slot message.caller 0))
    (totalBound h) hq (firstBound h)
  simp only [Nat.reducePow, slot] at pack
  rw [pack]
  refine writeThen (cost := 255000) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine Triple.consequence (next t u g' low' (beforeRead same update)) ?_ (fun _ h => h)
  intro e he
  exact he.mono (by intro f mem; simp only [editMem, List.mem_cons,
    List.mem_nil_iff, or_false] at mem ⊢; grind)

end WeightedValidator.Config
