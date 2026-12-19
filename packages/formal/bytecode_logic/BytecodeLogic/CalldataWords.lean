import BytecodeLogic.Calldata

/-!
# The words that the ABI decoder of `verify` reads

The call data `verifyCalldata key hash signature` read as the decoder of
`verify(bytes,bytes32,bytes)` reads it: the selector in the high four bytes of the first word, the
three words of the head, the lengths of `key` and `signature`, and the size of the call data,
with `padded key.size` and `padded signature.size` for the sizes of their padded bytes.
-/

namespace BytecodeLogic

/-- The words of `verifyCalldata key hash signature` that the decoder reads, for a hash that is a
word and a key and a signature below `2 ^ 61` bytes. -/
theorem verifyCalldata_words {data key signature : ByteArray} {hash : Nat}
    (hdata : data = verifyCalldata key hash signature) (hh : hash < 2 ^ 256)
    (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61) :
    beAt data 0 32 / 2 ^ 224 = VERIFY_SELECTOR ∧ beAt data 4 32 = 0x60 ∧
      beAt data 36 32 = hash ∧ beAt data 68 32 = 0x80 + padded key.size ∧
      beAt data 100 32 = key.size ∧
      beAt data (4 + (128 + padded key.size)) 32 = signature.size ∧
      data.size = 0xa4 + padded key.size + padded signature.size := by
  subst hdata
  have hkp := padded_lt key.size
  refine ⟨?_, beAt_keyOffset .., by rw [beAt_hash, Nat.mod_eq_of_lt hh], ?_, ?_, ?_, ?_⟩
  · have h := beAt_div (verifyCalldata key hash signature) 0 4 28
    rw [beAt_selector] at h
    simp only [Nat.reduceAdd, Nat.reducePow] at h ⊢
    exact h
  · rw [beAt_sigOffset _ _ _ (by omega), sigOffset]
  · rw [beAt_keyLength, Nat.mod_eq_of_lt (by omega)]
  · have := beAt_sigLength key hash signature
    rw [sigOffset, Nat.mod_eq_of_lt (by omega)] at this
    exact this
  · rw [size_verifyCalldata, sigOffset]; omega

end BytecodeLogic
