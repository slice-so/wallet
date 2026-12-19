import BytecodeLogic.Erc7913
import BytecodeLogic.ByteStrings

/-!
# The call data of `verify`

Where `verifyCalldata key hash signature` holds each argument: the words of its head, the lengths
and the bytes of `key` and `signature`.
-/

namespace BytecodeLogic

open EthLib.Base (byteAtOrZero U256)

theorem size_encodeBytes (b : ByteArray) : (encodeBytes b).size = 32 + padded b.size := by
  simp only [encodeBytes, ByteArray.size_append, size_word, size_zeros, padded]
  omega

/-- The offset of `signature`'s length in the head, `0x60` past the selector plus `key`'s tail. -/
def sigOffset (key : ByteArray) : Nat := 0x80 + padded key.size

/-- The offset in the call data of the first byte of `signature`, `4 + sigOffset key + 32`, in the
form `4 + (128 + (padded key.size + 32))`. -/
def sdOf (key : ByteArray) : Nat := 4 + (128 + (padded key.size + 32))

theorem size_verifyCalldata (key : ByteArray) (hash : Nat) (signature : ByteArray) :
    (verifyCalldata key hash signature).size = 4 + sigOffset key + 32 + padded signature.size := by
  simp only [verifyCalldata, ByteArray.size_append, size_beBytes, size_word, size_encodeBytes,
    sigOffset]
  omega

/-- Sizes of joins of byte strings, by linear arithmetic. -/
macro "sz" : tactic => `(tactic| ((try simp only [ByteArray.size_append, size_beBytes, size_word,
  size_encodeBytes, size_zeros, sigOffset, padded]) <;> omega))

section

variable (key : ByteArray) (hash : Nat) (signature : ByteArray)

local notation "D" => verifyCalldata key hash signature

theorem beAt_selector : beAt D 0 4 = VERIFY_SELECTOR := by
  simp only [verifyCalldata]
  rw [beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_left (by sz), beAt_beBytes]
  rfl

theorem beAt_keyOffset : beAt D 4 32 = 0x60 := by
  simp only [verifyCalldata]
  rw [beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_right (by sz)]
  simp only [size_beBytes, Nat.sub_self, beAt_word]

theorem beAt_hash : beAt D 36 32 = hash % 2 ^ 256 := by
  simp only [verifyCalldata]
  rw [beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_right (by sz)]
  simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self, beAt_word]

theorem beAt_sigOffset (hk : key.size < 2 ^ 64) : beAt D 68 32 = sigOffset key := by
  simp only [verifyCalldata]
  rw [beAt_append_left (by sz),
    beAt_append_left (by sz),
    beAt_append_right (by sz)]
  simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self, beAt_word,
    size_encodeBytes, sigOffset]
  have := padded_lt key.size
  omega

theorem beAt_keyLength : beAt D 100 32 = key.size % 2 ^ 256 := by
  simp only [verifyCalldata, encodeBytes]
  rw [beAt_append_left (by sz), beAt_append_right (by sz), beAt_append_left (by sz),
    beAt_append_left (by sz)]
  simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self, beAt_word]

theorem byte_key {i : Nat} (hi : i < key.size) : byteAtOrZero D (132 + i) = byteAtOrZero key i := by
  simp only [verifyCalldata, encodeBytes]
  rw [byte_append_left (by sz), byte_append_right (by sz) (j := 132 + i - 100) (by sz),
    byte_append_left (by sz), byte_append_right (by sz) (j := i) (by sz)]

theorem beAt_sigLength : beAt D (4 + sigOffset key) 32 = signature.size % 2 ^ 256 := by
  simp only [verifyCalldata, encodeBytes]
  rw [beAt_append_right (by sz), beAt_append_left (by sz), beAt_append_left (by sz),
    show 4 + sigOffset key - (beBytes 4 VERIFY_SELECTOR ++ word 0x60 ++ word hash ++
      word (0x60 + (word key.size ++ key ++ zeros ((32 - key.size % 32) % 32)).size) ++
      (word key.size ++ key ++ zeros ((32 - key.size % 32) % 32))).size = 0 by sz, beAt_word]

theorem byte_sig {i : Nat} (hi : i < signature.size) :
    byteAtOrZero D (4 + sigOffset key + 32 + i) = byteAtOrZero signature i := by
  simp only [verifyCalldata, encodeBytes]
  rw [byte_append_right (by sz) (j := 32 + i) (by sz), byte_append_left (by sz),
    byte_append_right (by sz) (j := i) (by sz)]

theorem beAt_key {j m : Nat} (h : j + m ≤ key.size) : beAt D (132 + j) m = beAt key j m :=
  beAt_congr fun t ht => by rw [Nat.add_assoc, byte_key key hash signature (by omega)]

theorem beAt_sig {j m : Nat} (h : j + m ≤ signature.size) :
    beAt D (4 + sigOffset key + 32 + j) m = beAt signature j m :=
  beAt_congr fun t ht => by rw [Nat.add_assoc, byte_sig key hash signature (by omega)]

end

/-- The byte of `key` at `i`, as the first byte of the word of the call data at `132 + i`. -/
theorem byte_of_load {key signature : ByteArray} {hash i : Nat} (hi : i < key.size) :
    beAt (verifyCalldata key hash signature) (132 + i) 32 / 2 ^ 248 = (byteAtOrZero key i).toNat := by
  have h := beAt_div (verifyCalldata key hash signature) (132 + i) 1 31
  rw [beAt_one, byte_key key hash signature hi] at h
  simp only [Nat.reduceAdd, Nat.reducePow] at h ⊢
  exact h

/-- The byte of `signature` at `a`, as the first byte of the word of the call data at
`a + sdOf key`. -/
theorem byte_of_sig {key signature : ByteArray} {hash a : Nat} (ha : a < signature.size) :
    beAt (verifyCalldata key hash signature) (a + sdOf key) 32 / 2 ^ 248 =
      (byteAtOrZero signature a).toNat := by
  have hp : a + sdOf key = 4 + sigOffset key + 32 + a := by unfold sdOf sigOffset; omega
  have h := beAt_div (verifyCalldata key hash signature) (4 + sigOffset key + 32 + a) 1 31
  rw [beAt_one, byte_sig key hash signature ha] at h
  rw [hp]
  exact h

/-- The two bytes of `signature` from `a + 1`, read from the call data. -/
theorem length_of_sig {key signature : ByteArray} {hash a : Nat} (ha : a + 3 ≤ signature.size) :
    beAt (verifyCalldata key hash signature) (a + (1 + sdOf key)) 2 = beAt signature (a + 1) 2 := by
  rw [show a + (1 + sdOf key) = 4 + sigOffset key + 32 + (a + 1) by unfold sdOf sigOffset; omega,
    beAt_sig key hash signature (by omega)]

end BytecodeLogic
