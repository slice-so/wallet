import WeightedValidator.Proofs.OpCalldata
import BytecodeLogic.RecoverBytes

namespace WeightedValidator
open BytecodeLogic

def opSignatureOffset (op : PackedUserOperation) :=
  288 + (encodeBytes op.initCode).size + (encodeBytes op.callData).size +
    (encodeBytes op.paymasterAndData).size

/-- The ninth tuple word locates the signature after all three earlier byte arrays. -/
theorem opSignature (op : PackedUserOperation) (hash : Nat)
    (hs : (opCalldata op hash).size < 2 ^ 61) :
    let data := opCalldata op hash
    let offset := opSignatureOffset op
    beAt data 324 32 = offset ∧ beAt data (68 + offset) 32 = op.signature.size ∧
    100 + offset + op.signature.size ≤ data.size ∧
    slice data (100 + offset) (100 + offset + op.signature.size) = op.signature := by
  intro data offset
  have fit : 100 + offset + op.signature.size ≤ data.size := by
    unfold data opCalldata opTuple offset opSignatureOffset
    simp only [ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
    have := le_padded op.signature.size
    omega
  change data.size < 2 ^ 61 at hs
  refine ⟨?_, ?_, fit, ?_⟩
  · unfold data opCalldata opTuple
    rw [beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.reduceSub]
    iterate 4 rw [beAt_append_left (by sz)]
    rw [beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_word, Nat.reduceAdd, Nat.sub_self, beAt_word]
    exact Nat.mod_eq_of_lt (show offset < 2 ^ 256 by omega)
  · have bound : op.signature.size < 2 ^ 256 := by omega
    unfold data opCalldata opTuple offset opSignatureOffset
    rw [beAt_append_right (by sz)]
    rw [beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd,
      Nat.add_sub_cancel_left, Nat.sub_self]
    unfold encodeBytes
    rw [beAt_append_left (by sz), beAt_append_left (by sz), beAt_word, Nat.mod_eq_of_lt bound]
  · apply EthLib.Base.eq_of_byteAtOrZero (by rw [Recovery.size_slice fit]; omega)
    intro j
    rw [slice, EthLib.Base.byteAtOrZero_extract]
    by_cases hj : j < op.signature.size
    · rw [ite_eq_left (by omega)]
      apply UInt8.toNat_inj.mp
      rw [← beAt_one, ← beAt_one]
      unfold data opCalldata opTuple offset opSignatureOffset
      rw [beAt_append_right (by sz)]
      rw [beAt_append_right (by sz)]
      simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd]
      rw [show 100 + (288 + (encodeBytes op.initCode).size + (encodeBytes op.callData).size +
        (encodeBytes op.paymasterAndData).size) + j - 68 - (288 + (encodeBytes op.initCode).size +
        (encodeBytes op.callData).size + (encodeBytes op.paymasterAndData).size) = 32 + j by omega]
      unfold encodeBytes
      rw [beAt_append_left (by sz), beAt_append_right (by sz), size_word, Nat.add_sub_cancel_left]
    · rw [ite_eq_right (by omega), EthLib.Base.byteAtOrZero_of_size_le (by omega)]

end WeightedValidator
