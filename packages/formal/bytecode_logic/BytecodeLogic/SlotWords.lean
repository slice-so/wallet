import BytecodeLogic.StorageRead
import BytecodeLogic.ByteStrings

/-!
# Low bits of storage words and empty reverts

The masks keep a residue modulo a power of two. Two ISZEROs encode a nonzero byte as one.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

theorem slotMask (x : U256) {n : Nat} (hn : n ≤ 256) :
    bitwiseAnd (w (2 ^ n - 1)) x = w (x.toNat % 2 ^ n) := by
  have hm : 2 ^ n - 1 < 2 ^ 256 := by
    have := Nat.pow_le_pow_right (by decide : 0 < 2) hn
    omega
  apply BitVec.eq_of_toNat_eq
  rw [bitwiseAnd, BitVec.toNat_and, w_toNat hm, Nat.and_comm,
    Nat.and_two_pow_sub_one_eq_mod, w_toNat (by
      exact Nat.lt_of_le_of_lt (Nat.mod_le _ _) x.isLt)]

theorem slotMaskRight (x : U256) {n : Nat} (hn : n ≤ 256) :
    bitwiseAnd x (w (2 ^ n - 1)) = w (x.toNat % 2 ^ n) := by
  rw [← slotMask x hn]
  exact BitVec.and_comm ..

theorem slotBool (x : U256) :
    wordBytes (isZero (isZero (bitwiseAnd (w 255) x))) =
      word (if decide (x.toNat % 256 ≠ 0) then 1 else 0) := by
  rw [slotMask x (n := 8) (by decide), isZero_w (by omega)]
  by_cases h : x.toNat % 256 = 0
  · rw [ite_eq_left h, ite_eq_right (by simp [h])]
    exact wordBytes_w (n := 0) (by decide)
  · rw [ite_eq_right h, ite_eq_left (by simp [h])]
    exact wordBytes_w (n := 1) (by decide)

/-- REVERT with an empty range stops with an error at every gas. -/
theorem emptyRevert {fork : Fork} {code : ByteArray} {message : Message fork}
    {pc size gas : Nat} {facts : List (Nat × ByteArray)} {state : State.TransactionState}
    {substate : Substate} {rd : ByteArray} {rest : List U256}
    (hf : .byzantium ≤ fork) (hlt : pc < code.size) (hop : code[pc] = 0xfd) :
    HoareGA fork (Known code message pc (0 :: 0 :: rest) size facts gas state substate rd)
      Failed := by
  intro evm h
  obtain ⟨after, hr, hs, -, he, -⟩ := revertGA (size := 0) hf hlt hop
    (by rw [extendMemory_of_length_eq_zero]; exact Nat.zero_le _) evm h.1
  exact ⟨after, hr, hs, by rw [he]; decide⟩

/-- Allow the cold price for a read and continue with the remaining gas. -/
theorem slotReadThen {fork : Fork} {code : ByteArray} {message : Message fork}
    {pc size gas cost : Nat} {facts : List (Nat × ByteArray)} {state : State.TransactionState}
    {substate : Substate} {rd : ByteArray} {rest : List U256} {key : U256}
    {Q : Evm fork Nat → Prop} (hf : .berlin ≤ fork) (hlt : pc < code.size)
    (hop : code[pc] = 0x54) (hg : 2100 + cost ≤ gas)
    (next : ∀ g, cost ≤ g → HoareGA fork (Known code message (pc + 1)
      (state.getStorage message.currentTarget key.toBeBytes :: rest) size facts g
      (state.recordStorageRead message.currentTarget key.toBeBytes)
      (accessSlot message substate key) rd) Q) :
    HoareGA fork (Known code message pc (key :: rest) size facts gas state substate rd) Q := by
  refine Triple.seq (sload_knownGA hf hlt hop rfl
    (Nat.le_trans (sloadPrice_le _) (by omega))) (next _ ?_)
  split <;> omega

theorem slotBoolRight (x : U256) :
    wordBytes (isZero (isZero (bitwiseAnd x (w 255)))) =
      word (if decide (x.toNat % 256 ≠ 0) then 1 else 0) := by
  rw [← slotBool x, show bitwiseAnd x (w 255) = bitwiseAnd (w 255) x from BitVec.and_comm ..]

theorem slotLow64 (x : U256) :
    wordBytes (bitwiseAnd (bitwiseAnd (w (2 ^ 64 - 1)) x) (w (2 ^ 64 - 1))) =
      word (x.toNat % 2 ^ 64) := by
  rw [slotMaskRight _ (n := 64) (by decide), slotMask x (n := 64) (by decide),
    w_toNat (by omega), Nat.mod_mod, wordBytes_w (by omega)]

end BytecodeLogic
