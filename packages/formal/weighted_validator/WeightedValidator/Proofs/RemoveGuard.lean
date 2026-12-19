import WeightedValidator.ConfigLists
import WeightedValidator.Proofs.OwnerRead
import WeightedValidator.Proofs.ConfigChanged

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

def shrinkMem (h o : U256) (head : Nat) :=
  [(320, wordBytes (w head)), (416, wordBytes (w (link o))),
   (256, wordBytes (w (total h - weight o))), (352, wordBytes (w (count h - 1))),
   (64, wordBytes 480#256), (288, wordBytes (w (threshold h)))]

theorem decCount {n : Nat} (hn : n < 2 ^ 16) (nz : n ≠ 0) :
    add 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff#256 (w n) =
    w (n - 1) := by
  apply BitVec.eq_of_toNat_eq
  rw [add, BitVec.toNat_add, w_toNat (by omega), w_toNat (by omega)]
  rw [w_toNat (by omega)]
  omega

theorem maskCount {n : Nat} (hn : n < 2 ^ 16) : bitwiseAnd (w n) 65535#256 = w n :=
  (BitVec.and_comm ..).trans (mask16 hn)

-- Check the remaining total, the checked count decrement and the remaining quorum.
set_option maxHeartbeats 4200000 in
theorem shrink {h o : U256} {cost : Nat} {tail : List U256}
    {valid : Prop} {effect : TransactionState → Prop}
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 5) (hg : 2000 + cost ≤ gas)
    (bad : valid → canRemove h o)
    (next : ∀ g, cost ≤ g → weight o < total h → count h ≠ 0 → threshold h ≤ total h - weight o →
      HoareG fork (Known (codeWith imm) message 0x5de (384#256 :: 256#256 :: tail)
        480 (shrinkMem h o (firstOwner h)) g s ss .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message 0x522 (384#256 :: 256#256 :: tail)
      480 (ownerMem h o) gas s ss .empty) (Result valid effect) := by
  have bound := totalBound h
  have old := weightBound o
  have quorum := thresholdBound h
  have hc := countBound h
  unfold ownerMem
  cfg_to 0x534
  rw [mask24 bound, mask24 old, greaterThan_w (by omega) (by omega)]
  by_cases left : weight o < total h
  case neg =>
    rw [ite_eq_right left]
    cfg_to 0x565
    exact reject hf (by validator_code) (by validator_code) (by decide)
      (fun v => left (bad v).2.2.1)
  rw [ite_eq_left left]
  cfg_to 0x3784
  have diff : total h - weight o < 2 ^ 24 := by omega
  rw [mask24 bound, mask24 old, sub_w (by omega) (Nat.le_of_lt left), greaterThan_w (by omega) (by decide),
    ite_eq_right (show ¬total h - weight o > 16777215 by omega)]
  cfg_to 0x3797
  rw [mask24 diff, maskCount hc]
  by_cases zero : count h = 0
  · rw [zero]
    cfg_to 0x3770
    exact reject hf (by validator_code) (by validator_code) (by decide)
      (fun v => (bad v).2.2.2.1 zero)
  have nz : w (count h) ≠ 0 := by
    intro eq
    have := congrArg BitVec.toNat eq
    rw [w_toNat (by omega)] at this
    exact zero this
  cfg_to 0x5ac
  rw [decCount hc zero, mask16 (show count h - 1 < 2 ^ 16 by omega),
    mask24 diff, mask24 quorum, greaterThan_w (by omega) (by omega)]
  by_cases ok : threshold h ≤ total h - weight o
  · rw [ite_eq_right (Nat.not_lt.mpr ok)]
    cfg_to 0x5de
    refine keepMem (next _ (by omega) left zero ok) ?_
    intro f mem
    simp only [shrinkMem, List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢
    grind
  · rw [ite_eq_left (Nat.lt_of_not_le ok)]
    cfg_to 0x5dd
    exact reject hf (by validator_code) (by validator_code) (by decide)
      (fun v => ok (bad v).2.2.2.2)

end WeightedValidator.Config
