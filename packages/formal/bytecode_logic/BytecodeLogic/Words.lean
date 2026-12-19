import BytecodeLogic.Bytes

/-!
# Words and bytes

The operations of the EVM on words that are numbers below `2 ^ 256`, read as operations on
numbers; big-endian reads of byte strings (`beAt`) over joins of byte strings; and `cnorm`, which
reads the words of a frame as numbers and decides each comparison that linear arithmetic decides
from the hypotheses.
-/

namespace BytecodeLogic

open EthLib.Base (byteAtOrZero U256)
open EthLib.Base.ByteOrder
open EthLib.Execution.Evm

/-- A word that is a number. -/
abbrev w (n : Nat) : U256 := BitVec.ofNat 256 n

/-! ## Operations on words -/

theorem w_toNat {n : Nat} (h : n < 2 ^ 256) : (w n).toNat = n := by
  simp [w, Nat.mod_eq_of_lt h]

theorem add_w (a b : Nat) : add (w a) (w b) = w (a + b) := by
  apply BitVec.eq_of_toNat_eq; simp [add, w, BitVec.toNat_add]

theorem sub_w {a b : Nat} (ha : a < 2 ^ 256) (h : b ≤ a) : sub (w a) (w b) = w (a - b) := by
  apply BitVec.eq_of_toNat_eq
  have hb : b < 2 ^ 256 := by omega
  simp only [sub, w, BitVec.toNat_sub, BitVec.toNat_ofNat, Nat.mod_eq_of_lt ha,
    Nat.mod_eq_of_lt hb]
  rw [Nat.mod_eq_of_lt (by omega : a - b < 2 ^ 256)]
  omega

theorem lessThan_w {a b : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256) :
    lessThan (w a) (w b) = if a < b then 1 else 0 := by
  simp [lessThan, w_toNat ha, w_toNat hb]

theorem slt_w {a b : Nat} (ha : a < 2 ^ 255) (hb : b < 2 ^ 255) :
    signedLessThan (w a) (w b) = if a < b then 1 else 0 := by
  have ha' : a < 2 ^ 256 := by omega
  have hb' : b < 2 ^ 256 := by omega
  simp only [signedLessThan, U256.toSigned, w_toNat ha', w_toNat hb', ha, hb, ite_true]
  by_cases h : a < b
  · simp [h]
  · simp [h]

theorem greaterThan_w {a b : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256) :
    greaterThan (w a) (w b) = if a > b then 1 else 0 := by
  simp [greaterThan, w_toNat ha, w_toNat hb]

theorem equal_w {a b : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256) :
    equal (w a) (w b) = if a = b then 1 else 0 := by
  unfold equal
  by_cases h : a = b
  · simp [h]
  · have : w a ≠ w b := fun e => h (by
      have := congrArg BitVec.toNat e; rwa [w_toNat ha, w_toNat hb] at this)
    simp [h, this]

theorem isZero_w {a : Nat} (ha : a < 2 ^ 256) : isZero (w a) = if a = 0 then 1 else 0 := by
  unfold isZero
  by_cases h : a = 0
  · simp [h]
  · have : w a ≠ 0 := fun e => h (by
      have := congrArg BitVec.toNat e; rwa [w_toNat ha] at this)
    simp only [this, h, ite_false]

theorem isZero_ite (p : Prop) [Decidable p] :
    isZero (if p then 1 else 0) = if p then 0 else 1 := by
  by_cases h : p <;> simp [h, isZero]

theorem ite_w (p : Prop) [Decidable p] : (if p then (1 : U256) else 0) = w (if p then 1 else 0) := by
  by_cases h : p <;> simp [h]

theorem shr_w {a : Nat} (s : Nat) (hs : s < 256) (ha : a < 2 ^ 256) :
    bitwiseShr (w s) (w a) = w (a / 2 ^ s) := by
  apply BitVec.eq_of_toNat_eq
  have hs' : (w s).toNat = s := w_toNat (by omega)
  simp only [bitwiseShr, hs', hs, ite_true, BitVec.toNat_ushiftRight, w_toNat ha,
    Nat.shiftRight_eq_div_pow]
  rw [w_toNat (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) ha)]

theorem shl_w {a : Nat} (s : Nat) (hs : s < 256) :
    bitwiseShl (w s) (w a) = w (a * 2 ^ s) := by
  apply BitVec.eq_of_toNat_eq
  have hs' : (w s).toNat = s := w_toNat (by omega)
  simp only [bitwiseShl, hs', hs, ite_true, BitVec.toNat_shiftLeft, w, BitVec.toNat_ofNat,
    Nat.shiftLeft_eq]
  rw [Nat.mod_mul_mod]

theorem and_w {a b : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256) :
    bitwiseAnd (w a) (w b) = w (a &&& b) := by
  apply BitVec.eq_of_toNat_eq
  simp only [bitwiseAnd, BitVec.toNat_and, w_toNat ha, w_toNat hb]
  rw [w_toNat (Nat.lt_of_le_of_lt Nat.and_le_left ha)]

theorem or_w {a b : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256) :
    bitwiseOr (w a) (w b) = w (a ||| b) := by
  apply BitVec.eq_of_toNat_eq
  simp only [bitwiseOr, BitVec.toNat_or, w_toNat ha, w_toNat hb]
  rw [w_toNat (Nat.or_lt_two_pow ha hb)]

theorem xor_w {a b : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256) :
    bitwiseXor (w a) (w b) = w (a ^^^ b) := by
  apply BitVec.eq_of_toNat_eq
  simp only [bitwiseXor, BitVec.toNat_xor, w_toNat ha, w_toNat hb]
  rw [w_toNat (Nat.xor_lt_two_pow ha hb)]

/-! The word `0`, which a simproc leaves as a numeral, as the number `0`. -/

theorem lessThan_zero_w {b : Nat} (hb : b < 2 ^ 256) :
    lessThan 0 (w b) = if 0 < b then 1 else 0 := lessThan_w (a := 0) (by decide) hb

theorem lessThan_w_zero {a : Nat} (ha : a < 2 ^ 256) :
    lessThan (w a) 0 = if a < 0 then 1 else 0 := lessThan_w (b := 0) ha (by decide)

theorem greaterThan_zero_w {b : Nat} (hb : b < 2 ^ 256) :
    greaterThan 0 (w b) = if 0 > b then 1 else 0 := greaterThan_w (a := 0) (by decide) hb

theorem greaterThan_w_zero {a : Nat} (ha : a < 2 ^ 256) :
    greaterThan (w a) 0 = if a > 0 then 1 else 0 := greaterThan_w (b := 0) ha (by decide)

theorem equal_zero_w {b : Nat} (hb : b < 2 ^ 256) :
    equal 0 (w b) = if 0 = b then 1 else 0 := equal_w (a := 0) (by decide) hb

theorem equal_w_zero {a : Nat} (ha : a < 2 ^ 256) :
    equal (w a) 0 = if a = 0 then 1 else 0 := equal_w (b := 0) ha (by decide)

theorem add_zero_w (b : Nat) : add 0 (w b) = w (0 + b) := add_w 0 b

theorem add_w_zero (a : Nat) : add (w a) 0 = w (a + 0) := add_w a 0

/-- An `if` whose condition fails, for a rewrite that proves the failure on the side. -/
theorem ite_of_not {α : Type} {p : Prop} [Decidable p] {a b : α} (h : ¬p) :
    (if p then a else b) = b := by simp [h]

/-- An `if` whose condition holds, for a rewrite that proves it on the side. -/
theorem ite_of {α : Type} {p : Prop} [Decidable p] {a b : α} (h : p) :
    (if p then a else b) = a := by simp [h]

/-! ## Big-endian reads -/

theorem beAt_lt (b : ByteArray) (i k : Nat) : beAt b i k < 256 ^ k := by
  have := ofBE_lt ((List.range k).map fun j => byteAtOrZero b (i + j))
  simpa [beAt] using this

theorem beAt32_lt (b : ByteArray) (i : Nat) : beAt b i 32 < 2 ^ 256 := by
  have := beAt_lt b i 32
  simpa using this

theorem loadWord_eq (d : ByteArray) (s : Nat) : loadWord d s 32 = w (beAt d s 32) := by
  simp [loadWord, beAt, bufferRead_eq]

theorem beAt_congr {b c : ByteArray} {i j k : Nat}
    (h : ∀ t < k, byteAtOrZero b (i + t) = byteAtOrZero c (j + t)) : beAt b i k = beAt c j k := by
  unfold beAt
  congr 1
  apply List.map_congr_left
  intro t ht
  exact h t (by simpa using ht)

theorem beAt_append_left {a b : ByteArray} {i k : Nat} (h : i + k ≤ a.size) :
    beAt (a ++ b) i k = beAt a i k :=
  beAt_congr fun t ht => by
    rw [EthLib.Base.byteAtOrZero_append]
    simp [show i + t < a.size by omega]

theorem beAt_append_right {a b : ByteArray} {i k : Nat} (h : a.size ≤ i) :
    beAt (a ++ b) i k = beAt b (i - a.size) k :=
  beAt_congr fun t ht => by
    rw [EthLib.Base.byteAtOrZero_append]
    simp only [show ¬ i + t < a.size by omega, ite_false]
    congr 1
    omega

theorem beAt_add (b : ByteArray) (i k m : Nat) :
    beAt b i (k + m) = beAt b i k * 256 ^ m + beAt b (i + k) m := by
  unfold beAt
  rw [List.range_add, List.map_append, EthLib.Base.ByteOrder.ofBE_append, List.map_map]
  simp only [List.length_map, List.length_range]
  congr 3
  funext t
  simp [Function.comp, Nat.add_assoc]

/-- The first `k` bytes of a read of `k + m` bytes. -/
theorem beAt_div (b : ByteArray) (i k m : Nat) : beAt b i (k + m) / 256 ^ m = beAt b i k := by
  rw [beAt_add, Nat.add_comm, Nat.add_mul_div_right _ _ (Nat.pow_pos (by decide)),
    Nat.div_eq_of_lt (beAt_lt _ _ _), Nat.zero_add]

theorem beAt_one (b : ByteArray) (i : Nat) : beAt b i 1 = (byteAtOrZero b i).toNat := by
  simp [beAt, EthLib.Base.ByteOrder.ofBE_eq_foldl]

theorem size_beBytes (k n : Nat) : (beBytes k n).size = k := by
  simp [beBytes, ByteArray.size]

theorem size_word (n : Nat) : (word n).size = 32 := size_beBytes 32 n

theorem size_zeros (n : Nat) : (zeros n).size = n := by
  simp [zeros, ByteArray.size]

theorem byteAtOrZero_beBytes (k n t : Nat) (ht : t < k) :
    byteAtOrZero (beBytes k n) t = (toBE k n)[t] := by
  have hs : t < (beBytes k n).size := by rw [size_beBytes]; exact ht
  simp [EthLib.Base.byteAtOrZero, beBytes, ByteArray.getElem_eq_getElem_data, ht]

theorem beAt_beBytes (k n : Nat) : beAt (beBytes k n) 0 k = n % 256 ^ k := by
  have hl : ((List.range k).map fun j => byteAtOrZero (beBytes k n) (0 + j)) = (toBE k n).toList := by
    apply List.ext_getElem
    · simp
    · intro t h1 _
      simp only [List.getElem_map, List.getElem_range, Nat.zero_add, Vector.getElem_toList]
      exact byteAtOrZero_beBytes k n t (by simpa using h1)
  unfold beAt
  rw [hl, EthLib.Base.ByteOrder.ofBE_toBE]

theorem beAt_word (n : Nat) : beAt (word n) 0 32 = n % 2 ^ 256 := by
  rw [word, beAt_beBytes]

theorem wordBytes_w {n : Nat} (h : n < 2 ^ 256) : wordBytes (w n) = word n := by
  simp [wordBytes, word, beBytes, EthLib.Base.U256.toBeBytes, w_toNat h]

theorem byteAtOrZero_zeros (n t : Nat) : byteAtOrZero (zeros n) t = 0 := by
  unfold EthLib.Base.byteAtOrZero
  split
  · simp [zeros, ByteArray.getElem_eq_getElem_data]
  · rfl

/-! ## Masks of high bytes

The code reads a `bytes2` or a `bytes20` from call data as a word masked to its high bytes. -/

/-- A mask of the high bits keeps them. -/
theorem and_high {q r j l : Nat} (hr : r < 2 ^ j) (hq : q < 2 ^ l) :
    (q * 2 ^ j + r) &&& ((2 ^ l - 1) * 2 ^ j) = q * 2 ^ j := by
  apply Nat.eq_of_testBit_eq
  intro b
  rw [Nat.testBit_and, show q * 2 ^ j + r = 2 ^ j * q + r by rw [Nat.mul_comm],
    Nat.testBit_two_pow_mul_add q hr, Nat.testBit_mul_two_pow, Nat.testBit_mul_two_pow,
    Nat.testBit_two_pow_sub_one]
  by_cases hb : b < j
  · simp [hb, show ¬ j ≤ b by omega]
  · simp only [hb, ite_false, show j ≤ b by omega, decide_true, Bool.true_and]
    by_cases hl : b - j < l
    · simp [hl]
    · simp only [hl, decide_false, Bool.and_false]
      rw [Nat.testBit_lt_two_pow (Nat.lt_of_lt_of_le hq (Nat.pow_le_pow_right (by omega) (by omega)))]
/-- The two bytes of a word read from `p`, in their place: what the code reads as `bytes2`. -/
theorem beAt_mask2 (d : ByteArray) (p : Nat) :
    beAt d p 32 &&& 115790322390251417039241401711187164934754157181743688420499462401711837020160 =
      beAt d p 2 * 2 ^ 240 := by
  have h := beAt_add d p 2 30
  have hq := beAt_lt d p 2
  have hr := beAt_lt d (p + 2) 30
  simp only [Nat.reducePow, Nat.reduceAdd] at h hq hr ⊢
  rw [h]
  exact and_high (j := 240) (l := 16) hr hq
/-- The twenty bytes of a word read from `p`, in their place: what the code reads as `bytes20`. -/
theorem beAt_mask20 (d : ByteArray) (p : Nat) :
    beAt d p 32 &&& 115792089237316195423570985008687907853269984665561335876943319670319585689600 =
      beAt d p 20 * 2 ^ 96 := by
  have h := beAt_add d p 20 12
  have hq := beAt_lt d p 20
  have hr := beAt_lt d (p + 20) 12
  simp only [Nat.reducePow, Nat.reduceAdd] at h hq hr ⊢
  rw [h]
  exact and_high (j := 96) (l := 160) hr hq

/-- The mask of the high twenty bytes keeps a `bytes20` already in its place. -/
theorem mask20_high {A : Nat} (hA : A < 2 ^ 160) :
    bitwiseAnd (115792089237316195423570985008687907853269984665561335876943319670319585689600#256)
      (w (A * 79228162514264337593543950336)) = w (A * 79228162514264337593543950336) := by
  have h := and_high (q := A) (r := 0) (j := 96) (l := 160) (by decide) hA
  simp only [Nat.reducePow, Nat.add_zero, Nat.reduceSub, Nat.reduceMul] at h
  have hb : A * 79228162514264337593543950336 < 2 ^ 256 := by omega
  rw [show (115792089237316195423570985008687907853269984665561335876943319670319585689600#256) =
    w 115792089237316195423570985008687907853269984665561335876943319670319585689600 from rfl,
    and_w (by decide) hb, Nat.and_comm, h]

/-! ## Words of a frame as numbers -/

/-- The words of the frame as numbers, and each comparison that linear arithmetic decides. -/
macro "cnorm" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| simp (disch := (first | omega | exact beAt32_lt _ _)) only
  [loadWord_eq, w_toNat, lessThan_w, slt_w, greaterThan_w, equal_w, isZero_w, isZero_ite, add_w,
    sub_w, lessThan_zero_w, lessThan_w_zero, greaterThan_zero_w, greaterThan_w_zero, equal_zero_w,
    equal_w_zero, add_zero_w, add_w_zero, Nat.zero_add, Nat.add_zero, shr_w, shl_w, and_w, or_w, xor_w, ite_true, ite_false, ite_of_not, ite_of, Nat.reduceAdd,
    Nat.reduceSub, Nat.reduceLT, BitVec.reduceOfNat, $ls,*])

end BytecodeLogic
