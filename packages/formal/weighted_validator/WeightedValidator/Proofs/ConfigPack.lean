import WeightedValidator.Proofs.ConfigRead

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

theorem mask16 {x : Nat} (hx : x < 2 ^ 16) : bitwiseAnd 65535#256 (w x) = w x := by
  rw [slotMask _ (n := 16) (by decide), w_toNat (by omega), Nat.mod_eq_of_lt hx]

theorem totalBound (h : U256) : total h < 2 ^ 24 := Nat.mod_lt _ (by decide)
theorem thresholdBound (h : U256) : threshold h < 2 ^ 24 := Nat.mod_lt _ (by decide)
theorem firstBound (h : U256) : firstOwner h < 2 ^ 160 := Nat.mod_lt _ (by decide)
theorem countBound (h : U256) : count h < 2 ^ 16 := Nat.mod_lt _ (by decide)
theorem weightBound (o : U256) : weight o < 2 ^ 24 := Nat.mod_lt _ (by decide)
theorem linkBound (o : U256) : link o < 2 ^ 160 := Nat.mod_lt _ (by decide)

/-- A field below a mask's first cleared bit survives it. -/
theorem kept {x n : Nat} {m : U256} (hx : x < 2 ^ n) (hn : n ≤ 256)
    (hm : w (2 ^ n - 1) &&& m = w (2 ^ n - 1)) : w x &&& m = w x := by
  have eq : w x &&& w (2 ^ n - 1) = w x := by
    change bitwiseAnd _ _ = _
    rw [slotMaskRight _ hn, w_toNat (Nat.lt_of_lt_of_le hx (Nat.pow_le_pow_right (by decide) hn)),
      Nat.mod_eq_of_lt hx]
  rw [← eq, BitVec.and_assoc, hm]

theorem mulField (k x : Nat) : mul (w k) (w x) = w (x * k) := by
  rw [Nat.mul_comm]
  exact (BitVec.ofNat_mul ..).symm

theorem packHeader (old : U256) {sum q head len : Nat}
    (hs : sum < 2 ^ 24) (hq : q < 2 ^ 24) (hh : head < 2 ^ 160) :
    bitwiseOr
      (bitwiseOr
        (bitwiseAnd
          (bitwiseOr
            (bitwiseOr (w sum)
              (bitwiseAnd old 0xffffffffffffffffffffffffffffffffffffffffffffffffffff000000000000#256))
            (mul 16777216#256 (w q)))
          0xffffffff00000000000000000000000000000000000000000000ffffffffffff#256)
        (bitwiseAnd (mul 281474976710656#256 (w head))
          0xffffffff0000ffffffffffffffffffffffffffffffffffffffffffffffffffff#256))
      (mul (w (2 ^ 208)) (w len)) = header old sum q head len := by
  simp only [bitwiseOr, bitwiseAnd, BitVec.and_or_distrib_right, BitVec.and_assoc, BitVec.reduceAnd]
  rw [mulField, mulField, mulField, kept (n := 48) (x := sum) (by omega) (by decide) (by decide),
    kept (n := 48) (x := q * 16777216) (by omega) (by decide) (by decide),
    kept (n := 208) (x := head * 281474976710656) (by omega) (by decide) (by decide),
    BitVec.or_comm (w sum)]
  rfl

end WeightedValidator.Config
