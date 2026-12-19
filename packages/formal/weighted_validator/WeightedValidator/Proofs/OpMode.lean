import WeightedValidator.Proofs.OpCalldata
import BytecodeLogic.Words

namespace WeightedValidator
open EthLib.Execution.Evm
open BytecodeLogic

theorem opNonce (op : PackedUserOperation) (hash : Nat) :
    loadWord (opCalldata op hash) 100 32 = op.nonce := by
  rw [loadWord_eq]
  unfold opCalldata opTuple
  rw [beAt_append_right (by sz)]
  simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.reduceSub]
  iterate 11 rw [beAt_append_left (by sz)]
  rw [beAt_append_right (by sz)]
  simp [size_word, beAt_word, w, Nat.mod_eq_of_lt op.nonce.isLt]

theorem opMode (op : PackedUserOperation) (hash : Nat) :
    isZero (isZero (bitwiseAnd (loadWord (opCalldata op hash) 100 32) (w (2 ^ 254)))) =
      w (replayableMode op).toNat := by
  rw [opNonce]
  have mask : bitwiseAnd op.nonce (w (2 ^ 254)) = w ((replayableMode op).toNat * 2 ^ 254) := by
    apply BitVec.eq_of_toNat_eq
    rw [bitwiseAnd, BitVec.toNat_and, w_toNat (by decide), w_toNat (by
      cases replayableMode op <;> decide)]
    refine Nat.eq_of_testBit_eq fun j => ?_
    unfold replayableMode
    by_cases hij : 254 = j <;> cases h : op.nonce.toNat.testBit 254
    · subst j; simp [h]
    · subst j; simp [h]
    · simp [Nat.testBit_two_pow_of_ne hij]
    · simp [Nat.testBit_two_pow_of_ne hij]
  rw [mask]
  cases replayableMode op <;> decide

end WeightedValidator
