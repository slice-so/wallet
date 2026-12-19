import BytecodeLogic.Calldata
import BytecodeLogic.ByteStrings

/-!
# The bytes of the encoded call

The encoder of the code leaves in memory, from `p + 32`, a run of pieces: the selector's word,
the last bytes of the word `0x60`, the digest, the signature's offset, the key's length, bytes
and padding, the signature's length, bytes and padding. Joined, they are `verifyCalldata` of the
key, the digest and the signature (`encoded_eq`). The key and the signature are read from the
call data; within it they are slices of it (`bufferRead_slice`, `BytecodeLogic/ByteStrings.lean`),
and when the call data is `verifyCalldata key hash signature` the member's key and the entry's
signature are slices of `key` and `signature` (`slice_key_part`, `slice_sig_part`).
-/

namespace CompositeKeyVerifier.Encode

open EthLib.Base (byteAtOrZero)
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

/-- The selector's word and the last four bytes of the word `0x60` after it. -/
theorem head_bytes :
    wordBytes (1036829295478026037710316140930652791116508914853706801996140073055342821376#256) ++
      memoryReadBytes (wordBytes 96#256) 28 4 = beBytes 4 VERIFY_SELECTOR ++ word 0x60 := by
  decide

/-- The pieces that the encoder writes, joined, are the call data of `verify`. -/
theorem encoded_eq (key sig : ByteArray) (dg : Nat) (hdg : dg < 2 ^ 256)
    (hk : key.size < 2 ^ 64) (hs : sig.size < 2 ^ 64) :
    wordBytes (1036829295478026037710316140930652791116508914853706801996140073055342821376#256) ++
      memoryReadBytes (wordBytes 96#256) 28 4 ++ wordBytes (w dg) ++
      wordBytes (w (128 + padded key.size)) ++ wordBytes (w key.size) ++ key ++
      zeros (padded key.size - key.size) ++ wordBytes (w sig.size) ++ sig ++
      zeros (padded sig.size - sig.size) = verifyCalldata key dg sig := by
  have hp := padded_lt key.size
  rw [head_bytes, wordBytes_w hdg, wordBytes_w (by omega), wordBytes_w (by omega),
    wordBytes_w (by omega)]
  rw [show 128 + padded key.size = 0x60 + (encodeBytes key).size by
    rw [size_encodeBytes]; omega]
  simp only [verifyCalldata, encodeBytes, ByteArray.append_assoc]
  rw [show padded key.size - key.size = (32 - key.size % 32) % 32 by unfold padded; omega,
    show padded sig.size - sig.size = (32 - sig.size % 32) % 32 by unfold padded; omega]

theorem size_slice {d : ByteArray} {p q : Nat} (h : q ≤ d.size) : (slice d p q).size = q - p := by
  simp [slice, ByteArray.size_extract]; omega

/-- The bytes of a member of `verifyCalldata key hash signature` from its 21st byte, as the code
reads them, are those of the member in `key` from its 21st byte. -/
theorem slice_key_part {key signature : ByteArray} {hash m L : Nat} (h20 : 20 ≤ L)
    (hk : m + 2 + L ≤ key.size) :
    slice (verifyCalldata key hash signature) (m + 154) (m + 154 + (L - 20)) =
      slice (slice key (m + 2) (m + 2 + L)) 20 L := by
  have hsz := size_verifyCalldata key hash signature
  have hpad := le_padded key.size
  apply EthLib.Base.eq_of_byteAtOrZero
    (by rw [size_slice (by unfold sigOffset at hsz; omega), size_slice (by rw [size_slice hk]; omega)]
        ; omega)
  intro j
  rw [slice, slice, slice, EthLib.Base.byteAtOrZero_extract, EthLib.Base.byteAtOrZero_extract,
    EthLib.Base.byteAtOrZero_extract]
  by_cases hj : j < L - 20
  · simp only [show m + 154 + j < min (m + 154 + (L - 20))
      (verifyCalldata key hash signature).size by unfold sigOffset at hsz; omega, ite_true]
    rw [show m + 154 + j = 132 + (m + 2 + (20 + j)) by omega,
      byte_key key hash signature (by omega)]
    simp only [ByteArray.size_extract, show m + 2 + (20 + j) < min (m + 2 + L) key.size by omega,
      ite_true]
    exact (ite_eq_left (by omega)).symm
  · simp only [show ¬ m + 154 + j < min (m + 154 + (L - 20))
      (verifyCalldata key hash signature).size by omega, ite_false]
    simp [ByteArray.size_extract]
    omega

/-- The bytes of an entry's signature, as the code reads them from the call data
`verifyCalldata key hash signature`, are those of the entry in `signature`. -/
theorem slice_sig_part {key signature : ByteArray} {hash p N : Nat}
    (h : p + N ≤ signature.size) :
    slice (verifyCalldata key hash signature) (p + (4 + sigOffset key + 32))
      (p + (4 + sigOffset key + 32) + N) = slice signature p (p + N) := by
  have hsz := size_verifyCalldata key hash signature
  have hpad := le_padded signature.size
  apply EthLib.Base.eq_of_byteAtOrZero
    (by rw [size_slice (by omega), size_slice h]; omega)
  intro j
  rw [slice, slice, EthLib.Base.byteAtOrZero_extract, EthLib.Base.byteAtOrZero_extract]
  by_cases hj : j < N
  · simp only [show p + (4 + sigOffset key + 32) + j < min (p + (4 + sigOffset key + 32) + N)
      (verifyCalldata key hash signature).size by omega,
      show p + j < min (p + N) signature.size by omega, ite_true]
    rw [show p + (4 + sigOffset key + 32) + j = 4 + sigOffset key + 32 + (p + j) by omega,
      byte_sig key hash signature (by omega)]
  · simp only [show ¬ p + (4 + sigOffset key + 32) + j < min (p + (4 + sigOffset key + 32) + N)
      (verifyCalldata key hash signature).size by omega,
      show ¬ p + j < min (p + N) signature.size by omega, ite_false]

end CompositeKeyVerifier.Encode
