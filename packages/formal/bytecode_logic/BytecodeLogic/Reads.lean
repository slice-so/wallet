import BytecodeLogic.Words

/-!
# Words computed from bytes

The words that code computes from the bytes it reads, as numbers: a byte of a word (`byte_read`,
`getByte_zero_w`), masks of low bits and of an address, and additions and subtractions of words
that wrap around `2 ^ 256`.
-/

namespace BytecodeLogic

open EthLib.Base (U256)
open EthLib.Execution.Evm

/-- The first byte of a word, shifted right by 248 bits, left and right again, and masked with
`0xff`. -/
theorem byte_read {x : Nat} (hx : x < 2 ^ 256) :
    bitwiseAnd (255#256) (bitwiseShr (248#256) (bitwiseShl (248#256) (bitwiseShr (248#256) (w x))))
      = w (x / 2 ^ 248) := by
  have hq : x / 2 ^ 248 < 256 := Nat.div_lt_of_lt_mul (by simpa using hx)
  rw [show (248#256) = w 248 from rfl, shr_w 248 (by decide) hx, shl_w 248 (by decide),
    shr_w 248 (by decide) (by omega), Nat.mul_div_cancel _ (Nat.pow_pos (by decide)),
    show (255#256) = w 255 from rfl, and_w (by decide) (by omega)]
  congr 1
  apply Nat.eq_of_testBit_eq; intro j
  rw [Nat.testBit_and]
  by_cases hj : j < 8
  · have : (255 : Nat).testBit j = true := by
      rw [show (255:Nat) = 2^8 - 1 by rfl, Nat.testBit_two_pow_sub_one]; simp [hj]
    simp [this]
  · have : (255 : Nat).testBit j = false := by
      rw [show (255:Nat) = 2^8 - 1 by rfl, Nat.testBit_two_pow_sub_one]; simp [hj]
    rw [this, Bool.false_and, Nat.testBit_lt_two_pow]
    exact Nat.lt_of_lt_of_le hq (show 256 ≤ 2 ^ j from
      (show (256:Nat) = 2 ^ 8 by rfl) ▸ Nat.pow_le_pow_right (by decide) (by omega))
theorem mul_pow_div (i k : Nat) : i * 2 ^ k / 2 ^ k = i :=
  Nat.mul_div_cancel _ (Nat.pow_pos (by decide))

/-- The mask of the low byte keeps a byte. -/
theorem and_255 {i : Nat} (h : i < 256) : 255 &&& i = i := by
  apply Nat.eq_of_testBit_eq; intro j
  rw [Nat.testBit_and, show (255 : Nat) = 2 ^ 8 - 1 by rfl, Nat.testBit_two_pow_sub_one]
  by_cases hj : j < 8
  · simp [hj]
  · simp only [hj, decide_false, Bool.false_and]
    rw [Nat.testBit_lt_two_pow]
    exact Nat.lt_of_lt_of_le h (show 256 ≤ 2 ^ j from
      (show (256:Nat) = 2 ^ 8 by rfl) ▸ Nat.pow_le_pow_right (by decide) (by omega))

theorem isZero_one : isZero (1 : U256) = 0 := by decide

theorem isZero_zero : isZero (0 : U256) = 1 := by decide

/-! ## Masks and wrapping arithmetic -/

/-- The mask of the low 255 bits of a word. -/
theorem and_low255 (x : Nat) :
    57896044618658097711785492504343953926634992332820282019728792003956564819967 &&& x =
      x % 2 ^ 255 := by
  rw [show (57896044618658097711785492504343953926634992332820282019728792003956564819967 : Nat) =
    2 ^ 255 - 1 by decide, Nat.and_comm, Nat.and_two_pow_sub_one_eq_mod]

/-- `BYTE 0` of a word is its first byte. -/
theorem getByte_zero_w {x : Nat} (hx : x < 2 ^ 256) : getByte 0 (w x) = w (x / 2 ^ 248) := by
  have hq : x / 2 ^ 248 < 256 := Nat.div_lt_of_lt_mul (by simpa using hx)
  apply BitVec.eq_of_toNat_eq
  have h0 : ¬ 32 ≤ (0 : U256).toNat := by decide
  simp only [getByte, h0, ite_false, BitVec.toNat_and, BitVec.toNat_ushiftRight, w_toNat hx,
    Nat.shiftRight_eq_div_pow]
  rw [show (31 - (0 : U256).toNat) * 8 = 248 from rfl, show (255 : U256).toNat = 255 from rfl,
    Nat.and_comm, and_255 hq, w_toNat (by omega)]

/-- The mask of an address, on a word whose low 160 bits are `R`. -/
theorem and_mask160 {V R : Nat} (h : V % 2 ^ 160 = R) :
    bitwiseAnd (1461501637330902918203684832716283019655932542975#256) (w V) = w R := by
  apply BitVec.eq_of_toNat_eq
  simp only [bitwiseAnd, BitVec.toNat_and, w, BitVec.toNat_ofNat]
  rw [show (1461501637330902918203684832716283019655932542975 : Nat) % 2 ^ 256 = 2 ^ 160 - 1 by
    decide, Nat.and_comm, Nat.and_two_pow_sub_one_eq_mod,
    Nat.mod_mod_of_dvd _ (by decide : 2 ^ 160 ∣ 2 ^ 256), h]
  have : R < 2 ^ 160 := h ▸ Nat.mod_lt _ (by decide)
  rw [Nat.mod_eq_of_lt (by omega : R < 2 ^ 256)]

/-- Subtracting `2 ^ 256 - 1` from a word adds 1, below `2 ^ 256 - 1`. -/
theorem sub_max {x : Nat} (h : x + 1 < 2 ^ 256) :
    sub (w x) 115792089237316195423570985008687907853269984665640564039457584007913129639935#256 =
      w (x + 1) := by
  apply BitVec.eq_of_toNat_eq
  simp only [sub, w, BitVec.toNat_sub, BitVec.toNat_ofNat]
  have := h
  omega

theorem w_succ_ne {x : Nat} (h : x + 1 < 2 ^ 256) : w (x + 1) ≠ 0 := fun e => by
  have := congrArg BitVec.toNat e
  rw [w_toNat h] at this
  simp at this

theorem sub_max_w {s : Nat} :
    sub (w s) 115792089237316195423570985008687907853269984665640564039457584007913129639935#256 =
      w (s + 1) := by
  apply BitVec.eq_of_toNat_eq
  simp [sub, w]
  omega

/-- `L - 20` as the code computes it, by adding the word of `-20`. -/
theorem add_neg20 {L : Nat} (h : 20 ≤ L) (hL : L < 2 ^ 256) :
    add (w L) 115792089237316195423570985008687907853269984665640564039457584007913129639916#256 =
      w (L - 20) := by
  rw [show (115792089237316195423570985008687907853269984665640564039457584007913129639916#256) =
    w (2 ^ 256 - 20) from rfl, add_w]
  apply BitVec.eq_of_toNat_eq
  simp only [w, BitVec.toNat_ofNat]
  omega

/-- `x` rounded down to a multiple of 32, as the code computes it with a mask. -/
theorem and_not31 {x : Nat} (hx : x < 2 ^ 256) :
    x &&& 115792089237316195423570985008687907853269984665640564039457584007913129639904 =
      x - x % 32 := by
  have h := and_high (q := x / 32) (r := x % 32) (j := 5) (l := 251) (by omega)
    (by omega)
  have hx' : x / 32 * 2 ^ 5 + x % 32 = x := by omega
  rw [hx'] at h
  simp only [Nat.reducePow, Nat.reduceSub, Nat.reduceMul] at h
  rw [h]; omega

/-- `x - 32` as the code computes it, by adding the word of `-32`. -/
theorem add_neg32 {x : Nat} (h : 32 ≤ x) (hx : x < 2 ^ 256) :
    add (w x) 115792089237316195423570985008687907853269984665640564039457584007913129639904#256 =
      w (x - 32) := by
  rw [show (115792089237316195423570985008687907853269984665640564039457584007913129639904#256) =
    w (2 ^ 256 - 32) from rfl, add_w]
  apply BitVec.eq_of_toNat_eq
  simp only [w, BitVec.toNat_ofNat]
  omega

theorem one_add_w (i : Nat) : add (1#256) (w i) = w (i + 1) := by
  rw [show (1#256) = w 1 from rfl, add_w, Nat.add_comm]

theorem w_one_eq : (1 : U256) = w 1 := rfl

theorem ofNat_eq_w_mod (n : Nat) : BitVec.ofNat 256 n = w (n % 2 ^ 256) := by
  apply BitVec.eq_of_toNat_eq
  simp

end BytecodeLogic
