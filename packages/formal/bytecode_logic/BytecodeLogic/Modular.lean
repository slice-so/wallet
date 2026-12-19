import BytecodeLogic.Words

/-!
# Modular arithmetic on words

ADDMOD and MULMOD reduce the full sum and product before forming the result word.
-/

namespace BytecodeLogic

open EthLib.Execution.Evm

private theorem w_ne_zero {n : Nat} (hn : 0 < n) (hb : n < 2 ^ 256) : w n ≠ 0 := by
  intro h
  have he := congrArg BitVec.toNat h
  rw [w_toNat hb] at he
  simp at he
  omega

/-- ADDMOD with a positive modulus. -/
theorem addmod_w {a b n : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256)
    (hn : 0 < n) (hm : n < 2 ^ 256) :
    addmod (w a) (w b) (w n) = w ((a + b) % n) := by
  simp only [addmod, w_ne_zero hn hm, ite_false, w_toNat ha, w_toNat hb, w_toNat hm]

/-- MULMOD with a positive modulus. -/
theorem mulmod_w {a b n : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256)
    (hn : 0 < n) (hm : n < 2 ^ 256) :
    mulmod (w a) (w b) (w n) = w (a * b % n) := by
  simp only [mulmod, w_ne_zero hn hm, ite_false, w_toNat ha, w_toNat hb, w_toNat hm]

end BytecodeLogic
