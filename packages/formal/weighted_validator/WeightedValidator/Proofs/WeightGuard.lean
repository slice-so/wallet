import WeightedValidator.Proofs.OwnerRead

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {h o : U256} {amount : Nat} {tail : List U256}
  {valid : Prop} {effect : TransactionState → Prop}

-- The two zero checks execute different error blocks before and after the owner lookup.
set_option maxHeartbeats 1300000 in
theorem checkWeight {pc dest : Nat} {stack rest : List U256} {size : Nat}
    {facts : List (Nat × ByteArray)} {cost : Nat} {x : Nat}
    (hf : .shapella ≤ fork) (hx : x < 2 ^ 24) (hg : 500 + cost ≤ gas)
    (ht : rest.length ≤ 12)
    (layout :
      (pc = 0x1e47 ∧ dest = 0x1e87 ∧ size = 384 ∧ facts = configMem h ∧
        ∃ xs, stack = 256#256 :: 0 :: w x :: xs ∧ rest = 256#256 :: w x :: xs) ∨
      (pc = 0x1f07 ∧ dest = 0x1f39 ∧ size = 480 ∧ facts = ownerMem h o ∧
        stack = 0x1f39#256 :: sub 0 (w x) :: rest) ∨
      (pc = 0x4f0 ∧ dest = 0x522 ∧ size = 480 ∧ facts = ownerMem h o ∧
        stack = 0x522#256 :: sub 0 (w x) :: rest))
    (bad : valid → x ≠ 0)
    (next : ∀ g, cost ≤ g → x ≠ 0 →
      HoareG fork (Known (codeWith imm) message dest rest size facts g s ss .empty)
        (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message pc stack size facts gas s ss .empty)
      (Result valid effect) := by
  rcases layout with ⟨rfl,rfl,rfl,rfl,xs,rfl,rfl⟩ | ⟨rfl,rfl,rfl,rfl,rfl⟩ | ⟨rfl,rfl,rfl,rfl,rfl⟩
  · have len : xs.length ≤ 10 := by simp at ht; omega
    unfold configMem
    cfg_to 0x1e55
    rw [mask24 hx]
    by_cases zero : x = 0
    · rw [zero]
      cfg_to 0x1e86
      exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => bad v zero)
    have nz := nonzeroSub (by omega) zero
    cfg_to 0x1e87
    exact next _ (by omega) zero
  all_goals
    unfold ownerMem
    by_cases zero : x = 0
    · rw [zero]
      cfg_to 0
      exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => bad v zero)
    have nz := nonzeroSub (by omega) zero
    first
    | (cfg_to 0x1f39; exact next _ (by omega) zero)
    | (cfg_to 0x522; exact next _ (by omega) zero)

theorem underflow {x y : Nat} (hx : x < 2 ^ 24) (hy : y < 2 ^ 24) (lt : x < y) :
    greaterThan (sub (w x) (w y)) 16777215#256 = 1 := by
  have large : 16777215 < (sub (w x) (w y)).toNat := by
    rw [sub, BitVec.toNat_sub, w_toNat (by omega), w_toNat (by omega), Nat.mod_eq_of_lt (by omega)]
    omega
  unfold greaterThan
  exact ite_eq_left large

def weightedMem (h o : U256) (sum : Nat) :=
  [(256, wordBytes (w sum)), (448, wordBytes (markWord o)), (416, wordBytes (w (link o))),
   (384, wordBytes (w (weight o))), (64, wordBytes 480#256), (352, wordBytes (w (count h))),
   (320, wordBytes (w (firstOwner h))), (288, wordBytes (w (threshold h)))]

-- Both checked arithmetic helpers and the threshold test may revert.
set_option maxHeartbeats 3500000 in
theorem weigh (hf : .shapella ≤ fork) (hw : amount < 2 ^ 24)
    (ht : tail.length ≤ 5) (hg : 510000 ≤ gas)
    (bad : valid → weight o ≤ total h ∧ total h - weight o + amount < 2 ^ 24 ∧
      threshold h ≤ total h - weight o + amount)
    (next : ∀ g, 508000 ≤ g → weight o ≤ total h → total h - weight o + amount < 2 ^ 24 →
      threshold h ≤ total h - weight o + amount →
      HoareG fork (Known (codeWith imm) message 0x1f9c (384#256 :: 256#256 :: w amount :: tail)
        480 (weightedMem h o (total h - weight o + amount)) g s ss .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message 0x1f39 (384#256 :: 256#256 :: w amount :: tail)
      480 (ownerMem h o) gas s ss .empty) (Result valid effect) := by
  have bound := totalBound h
  have old := weightBound o
  have quorum := thresholdBound h
  unfold ownerMem
  cfg_to 0x3784
  rw [mask24 bound, mask24 old]
  by_cases le : weight o ≤ total h
  case neg =>
    rw [underflow bound old (by omega)]
    cfg_to 0x3770
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => le (bad v).1)
  have diff : total h - weight o < 2 ^ 24 := by omega
  rw [sub_w (by omega) le, greaterThan_w (by omega) (by decide),
    ite_eq_right (show ¬total h - weight o > 16777215 by omega)]
  cfg_to 0x37da
  rw [mask24 hw, mask24 diff, add_w, Nat.add_comm amount, greaterThan_w (by omega) (by decide)]
  by_cases fit : total h - weight o + amount < 2 ^ 24
  case neg =>
    rw [ite_eq_left (show total h - weight o + amount > 16777215 by omega)]
    cfg_to 0x3770
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => fit (bad v).2.1)
  rw [ite_eq_right (show ¬total h - weight o + amount > 16777215 by omega)]
  cfg_to 0x1f6a
  rw [mask24 fit, mask24 quorum, greaterThan_w (by omega) (by omega)]
  by_cases ok : threshold h ≤ total h - weight o + amount
  · rw [ite_eq_right (Nat.not_lt.mpr ok)]
    cfg_to 0x1f9c
    exact next _ (by omega) le fit ok
  · rw [ite_eq_left (Nat.lt_of_not_le ok)]
    cfg_to 0x1f9b
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => ok (bad v).2.2)

end WeightedValidator.Config
