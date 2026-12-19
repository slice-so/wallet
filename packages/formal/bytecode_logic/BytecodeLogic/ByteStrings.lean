import BytecodeLogic.Reads

/-!
# Byte strings

The size of a `bytes` padded with zeros to a multiple of 32 (`padded`), the bytes of joins of byte
strings, big-endian reads within a slice (`beAt_slice`) and of a word's bytes, and the bytes of
words read from call data and from memory.
-/

namespace BytecodeLogic

open EthLib.Base (byteAtOrZero U256)
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

/-- The size of a `bytes` padded with zeros to a multiple of 32. -/
def padded (n : Nat) : Nat := n + (32 - n % 32) % 32

theorem padded_mod (n : Nat) : padded n % 32 = 0 := by unfold padded; omega

theorem le_padded (n : Nat) : n ≤ padded n := by unfold padded; omega

theorem padded_lt (n : Nat) : padded n < n + 32 := by unfold padded; omega

theorem byte_append_left {a b : ByteArray} {i : Nat} (h : i < a.size) :
    byteAtOrZero (a ++ b) i = byteAtOrZero a i := by
  rw [EthLib.Base.byteAtOrZero_append]; simp [h]

theorem byte_append_right {a b : ByteArray} {i j : Nat} (h : a.size ≤ i) (hj : i - a.size = j) :
    byteAtOrZero (a ++ b) i = byteAtOrZero b j := by
  rw [EthLib.Base.byteAtOrZero_append]; simp [show ¬ i < a.size by omega, hj]

theorem beAt2_lt (b : ByteArray) (i : Nat) : beAt b i 2 < 2 ^ 16 := by
  have := beAt_lt b i 2
  simpa using this

theorem div248_lt (b : ByteArray) (i : Nat) : beAt b i 32 / 2 ^ 248 < 256 := by
  have := beAt32_lt b i
  exact Nat.div_lt_of_lt_mul (by simp only [Nat.reducePow, Nat.reduceMul] at this ⊢; exact this)

/-- A read within a slice is a read of the data. -/
theorem beAt_slice {d : ByteArray} {p q j k : Nat} (h : p + j + k ≤ q) :
    beAt (slice d p q) j k = beAt d (p + j) k :=
  beAt_congr fun t ht => by
    rw [slice, EthLib.Base.byteAtOrZero_extract, ← Nat.add_assoc]
    by_cases hs : p + j + t < d.size
    · simp only [show p + j + t < min q d.size by omega, ite_true]
    · simp only [show ¬ p + j + t < min q d.size by omega, ite_false]
      rw [EthLib.Base.byteAtOrZero_of_size_le (by omega)]

/-- The first byte of a word read from `p`. -/
theorem beAt_div248 (d : ByteArray) (p : Nat) : beAt d p 32 / 2 ^ 248 = beAt d p 1 := by
  have := beAt_div d p 1 31
  simpa using this

/-- A word read from data, as bytes, is the 32 bytes from there. -/
theorem bufferBytes_32 (d : ByteArray) (p : Nat) : bufferBytes d p 32 = word (beAt d p 32) := by
  rw [← wordBytes_w (beAt32_lt d p), ← loadWord_eq, wordBytes_loadWord_eq_bufferBytes]

/-- The 64 bytes read from `p` are the words read from `p` and from `p + 32`. -/
theorem word_bufferRead_64 (d : ByteArray) (p : Nat) :
    (⟨(bufferRead d p 64).toArray⟩ : ByteArray) = word (beAt d p 32) ++ word (beAt d (p + 32) 32) := by
  rw [← bufferBytes_eq, ← bufferBytes_32, ← bufferBytes_32]
  apply EthLib.Base.eq_of_byteAtOrZero (by simp [size_bufferBytes])
  intro j
  rw [EthLib.Base.byteAtOrZero_append, byteAtOrZero_bufferBytes, size_bufferBytes,
    byteAtOrZero_bufferBytes, byteAtOrZero_bufferBytes]
  by_cases hj : j < 32
  · simp [hj, show j < 64 by omega]
  · simp only [hj, ite_false]
    by_cases hj' : j < 64
    · simp [hj', show j - 32 < 32 by omega, show p + 32 + (j - 32) = p + j by omega]
    · simp [hj', show ¬ j - 32 < 32 by omega]

/-- A read of the call data within it is a slice of it. -/
theorem bufferRead_slice {data : ByteArray} {o n : Nat} (h : o + n ≤ data.size) :
    (⟨(bufferRead data o n).toArray⟩ : ByteArray) = slice data o (o + n) := by
  rw [← memoryReadBytes_eq_bufferRead data h]
  unfold memoryReadBytes slice
  split
  · subst_vars
    apply EthLib.Base.eq_of_byteAtOrZero (by simp)
    intro i
    simp [EthLib.Base.byteAtOrZero]
  · rfl

theorem wordBytes_toNat (x : U256) : wordBytes x = word x.toNat := by
  rw [← wordBytes_w x.isLt]
  simp [w]

theorem beAt_wordBytes {n : Nat} (h : n < 2 ^ 256) : beAt (wordBytes (w n)) 0 32 = n := by
  rw [wordBytes_w h, beAt_word, Nat.mod_eq_of_lt h]

/-- The word `0` is 32 zero bytes. -/
theorem wordBytes_zero : wordBytes 0 = zeros 32 := by decide

theorem read_zeros {n k : Nat} (h : n ≤ k) : memoryReadBytes (zeros k) 0 n = zeros n := by
  apply EthLib.Base.eq_of_byteAtOrZero
  · rw [size_memoryReadBytes (by rw [size_zeros]; omega), size_zeros]
  · intro i
    rw [byteAtOrZero_memoryReadBytes (by rw [size_zeros]; omega), byteAtOrZero_zeros,
      byteAtOrZero_zeros]
    split <;> rfl

/-- The low 28 bytes of a word of 32 bytes read from memory, where the last 28 are the first 28
bytes of the word `0x60`, are zero. -/
theorem low28_zero (M4 : ByteArray) (h4 : M4.size = 4) :
    bitwiseAnd (26959946667150639794667015087019630673637144422540572481103610249215#256)
      (loadWord (memoryReadBytes (M4 ++ wordBytes 96#256) 0 32) 0 32) = 0 := by
  obtain ⟨W, hW⟩ : ∃ W, W = memoryReadBytes (M4 ++ wordBytes 96#256) 0 32 := ⟨_, rfl⟩
  rw [← hW]
  have hlow : beAt W 4 28 = 0 := by
    have hc : beAt W 4 28 = beAt (word 96) 0 28 := beAt_congr fun t ht => by
      rw [hW, byteAtOrZero_memoryReadBytes (by rw [ByteArray.size_append, h4, size_wordBytes]; omega),
        ite_eq_left (by omega), Nat.zero_add,
        byte_append_right (by omega) (j := t) (by omega), wordBytes_w (by decide), Nat.zero_add]
    rw [hc, ← beAt_div (word 96) 0 28 4, beAt_word]
  have hsplit := beAt_add W 0 4 28
  rw [hlow, Nat.add_zero] at hsplit
  have hA := beAt_lt W 0 4
  rw [loadWord_eq, hsplit,
    show (26959946667150639794667015087019630673637144422540572481103610249215#256) =
      w (2 ^ 224 - 1) from rfl, and_w (by omega) (by omega), Nat.and_comm,
    show (256 : Nat) ^ 28 = 2 ^ 224 by decide,
    Nat.and_two_pow_sub_one_eq_mod, Nat.add_zero, Nat.mul_mod_left]
  rfl

end BytecodeLogic
