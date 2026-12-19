import BytecodeLogic.Words

/-!
# Addresses as words

An address is 20 bytes, so the word that CALLER and ADDRESS push is below `2 ^ 160`.
-/

namespace BytecodeLogic

open EthLib.Base (Address)

/-- An address, as a word, is below `2 ^ 160`. -/
theorem address_lt (a : Address) : a.toU256.toNat < 2 ^ 160 := by
  have h := EthLib.Base.ByteOrder.ofBE_lt a.toList
  rw [Vector.length_toList] at h
  exact Nat.lt_of_le_of_lt (Nat.mod_le _ _) h

end BytecodeLogic
