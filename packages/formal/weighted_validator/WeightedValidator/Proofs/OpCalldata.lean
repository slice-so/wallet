import WeightedValidator.Spec
import BytecodeLogic.Calldata

namespace WeightedValidator

open BytecodeLogic

/-- The two arguments read before validateUserOp accesses any fields of the tuple. -/
theorem opWords (op : PackedUserOperation) (hash : Nat) (hh : hash < 2 ^ 256) :
    let data := opCalldata op hash
    beAt data 0 32 / 2 ^ 224 = 0x97003203 ∧ beAt data 4 32 = 64 ∧
    beAt data 36 32 = hash ∧ 356 ≤ data.size := by
  dsimp only [opCalldata]
  refine ⟨?_, ?_, ?_, ?_⟩
  · have h := beAt_div (opCalldata op hash) 0 4 28
    simp only [opCalldata, Nat.reduceAdd, Nat.reducePow] at h ⊢
    rw [h, beAt_append_left (by sz), beAt_append_left (by sz),
      beAt_append_left (by sz), beAt_beBytes]
  · rw [beAt_append_left (by sz), beAt_append_left (by sz), beAt_append_right (by sz)]
    simp only [size_beBytes, Nat.sub_self, beAt_word]
  · rw [beAt_append_left (by sz), beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self,
      beAt_word, Nat.mod_eq_of_lt hh]
  · unfold opTuple
    sz

end WeightedValidator
