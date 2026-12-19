import WeightedValidator.Spec
import BytecodeLogic.Calldata

namespace WeightedValidator

open BytecodeLogic

theorem messageWords (sender hash : Nat) (sig : ByteArray)
    (ha : sender < 2 ^ 160) (hh : hash < 2 ^ 256) (hs : sig.size < 2 ^ 61) :
    let data := messageCalldata sender hash sig
    beAt data 0 32 / 2 ^ 224 = 0xf551e2ee ∧ beAt data 4 32 = sender ∧
    beAt data 36 32 = hash ∧ beAt data 68 32 = 96 ∧ beAt data 100 32 = sig.size ∧
    data.size = 132 + padded sig.size := by
  dsimp only [messageCalldata]
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
  · have h := beAt_div (messageCalldata sender hash sig) 0 4 28
    simp only [messageCalldata, Nat.reduceAdd, Nat.reducePow] at h ⊢
    rw [h, beAt_append_left (by sz), beAt_append_left (by sz),
      beAt_append_left (by sz), beAt_append_left (by sz), beAt_beBytes]
  · rw [beAt_append_left (by sz), beAt_append_left (by sz), beAt_append_left (by sz),
      beAt_append_right (by sz)]
    simp only [size_beBytes, Nat.sub_self, beAt_word, Nat.mod_eq_of_lt (show sender < 2 ^ 256 by omega)]
  · rw [beAt_append_left (by sz), beAt_append_left (by sz), beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self,
      beAt_word, Nat.mod_eq_of_lt hh]
  · rw [beAt_append_left (by sz), beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self,
      beAt_word]
  · rw [beAt_append_right (by sz)]
    unfold encodeBytes
    rw [beAt_append_left (by sz), beAt_append_left (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self,
      beAt_word, Nat.mod_eq_of_lt (show sig.size < 2 ^ 256 by omega)]
  · simp only [ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
    omega

end WeightedValidator
