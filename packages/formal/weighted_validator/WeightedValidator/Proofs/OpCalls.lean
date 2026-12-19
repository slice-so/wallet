import WeightedValidator.Proofs.OpCalldata
import BytecodeLogic.RecoverBytes

namespace WeightedValidator
open BytecodeLogic

/-- The fourth tuple word points past initCode to the length and bytes of callData. -/
theorem opCalls (op : PackedUserOperation) (hash : Nat)
    (hs : (opCalldata op hash).size < 2 ^ 61) :
    let data := opCalldata op hash
    let offset := 288 + (encodeBytes op.initCode).size
    beAt data 164 32 = offset ∧ beAt data (68 + offset) 32 = op.callData.size ∧
    100 + offset + op.callData.size ≤ data.size ∧
    slice data (100 + offset) (100 + offset + op.callData.size) = op.callData := by
  intro data offset
  have fit : 100 + offset + op.callData.size ≤ data.size := by
    unfold data opCalldata opTuple offset
    simp only [ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
    have := le_padded op.callData.size
    omega
  change data.size < 2 ^ 61 at hs
  refine ⟨?_, ?_, fit, ?_⟩
  · unfold data opCalldata opTuple
    rw [beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.reduceSub]
    iterate 9 rw [beAt_append_left (by sz)]
    rw [beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_word, Nat.reduceAdd, Nat.sub_self, beAt_word]
    exact Nat.mod_eq_of_lt (show offset < 2 ^ 256 by omega)
  · have bound : op.callData.size < 2 ^ 256 := by omega
    unfold data opCalldata opTuple offset
    rw [beAt_append_right (by sz)]
    iterate 2 rw [beAt_append_left (by sz)]
    rw [beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd,
      Nat.add_sub_cancel_left, Nat.sub_self]
    unfold encodeBytes
    rw [beAt_append_left (by sz), beAt_append_left (by sz), beAt_word, Nat.mod_eq_of_lt bound]
  · apply EthLib.Base.eq_of_byteAtOrZero (by rw [Recovery.size_slice fit]; omega)
    intro j
    rw [slice, EthLib.Base.byteAtOrZero_extract]
    by_cases hj : j < op.callData.size
    · rw [ite_eq_left (by omega)]
      apply UInt8.toNat_inj.mp
      rw [← beAt_one, ← beAt_one]
      unfold data opCalldata opTuple offset
      rw [beAt_append_right (by sz)]
      iterate 2 rw [beAt_append_left (by sz)]
      rw [beAt_append_right (by sz)]
      simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd]
      rw [show 100 + (288 + (encodeBytes op.initCode).size) + j - 68 -
        (288 + (encodeBytes op.initCode).size) = 32 + j by omega]
      unfold encodeBytes
      rw [beAt_append_left (by sz), beAt_append_right (by sz), size_word, Nat.add_sub_cancel_left]
    · rw [ite_eq_right (by omega), EthLib.Base.byteAtOrZero_of_size_le (by omega)]

end WeightedValidator
