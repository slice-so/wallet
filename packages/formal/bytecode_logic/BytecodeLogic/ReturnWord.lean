import BytecodeLogic.Words

namespace BytecodeLogic

open EthLib.Execution.Evm

/-- The size that the code computes for the returned word. -/
theorem sub_add_32 (p : Nat) : sub (add (32#256) (w p)) (w p) = w 32 := by
  apply BitVec.eq_of_toNat_eq
  simp only [sub, add, w, BitVec.toNat_sub, BitVec.toNat_add, BitVec.toNat_ofNat]
  omega

end BytecodeLogic
