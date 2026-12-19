import P256KeyVerifier.Proofs.Shapes
import BytecodeLogic.Calldata

/-!
# The public key and signature of the call of `verify`
-/

namespace P256KeyVerifier

open BytecodeLogic

variable {data key signature : ByteArray} {hash : Nat}

/-- The ABI tail contains the entire signature. -/
theorem body_signature (hd : data = verifyCalldata key hash signature) :
    sdOf key + signature.size ≤ data.size ∧
    slice data (sdOf key) (sdOf key + signature.size) = signature := by
  subst data
  have fit : sdOf key + signature.size ≤ (verifyCalldata key hash signature).size := by
    rw [size_verifyCalldata, sdOf, sigOffset]
    have := le_padded signature.size
    omega
  refine ⟨fit, ?_⟩
  apply EthLib.Base.eq_of_byteAtOrZero
  · simp [slice, Nat.min_eq_left fit]
  intro i
  rw [slice, EthLib.Base.byteAtOrZero_extract, Nat.min_eq_left fit]
  by_cases hi : i < signature.size
  · rw [ite_eq_left (by omega), show sdOf key = 4 + sigOffset key + 32 by
      unfold sdOf sigOffset; omega]
    exact byte_sig key hash signature hi
  · rw [ite_eq_right (by omega), EthLib.Base.byteAtOrZero_of_size_le (by omega)]

/-- Only a key of exactly 64 bytes yields coordinates from the call data. -/
theorem body_key (hd : data = verifyCalldata key hash signature) :
    (keyOk data key.size 132 = true ↔ KeyValid key) ∧
    (KeyValid key → keyX data key.size 132 = beAt key 0 32 ∧
      keyY data key.size 132 = beAt key 32 32 ∧
      curve (beAt key 0 32) (beAt key 32 32) = true) := by
  subst data
  by_cases hk : key.size = 64
  · have hx := beAt_key key hash signature (j := 0) (m := 32) (by omega)
    have hy := beAt_key key hash signature (j := 32) (m := 32) (by omega)
    rw [Nat.add_zero] at hx
    simp only [keyOk, keyX, keyY, hk, ite_true, hx, hy, decide_true, Bool.true_and,
      curve, decide_eq_true_eq, KeyValid, true_and]
    exact id
  · simp [keyOk, KeyValid, hk]

end P256KeyVerifier
