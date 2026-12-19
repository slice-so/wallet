import AuthorizationRevocationRegistry.Proofs.IssuerReturn
import BytecodeLogic.Writes
import BytecodeLogic.SlotWords
import BytecodeLogic.EmptyCopy

/-! # The error exits of the signature check -/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate}

variable {g issuer id hash off len size p : Nat} {rd : ByteArray}

/-- Returning false from the check reverts with InvalidSignature. -/
theorem issuerRevert (hf : .shapella ≤ fork) (hp : 128 ≤ p) (hw : p < 2 ^ 32)
    (hg : 100 + growth size (p + 32) ≤ g) :
    HoareGA fork (Known CODE message 0x4b3
      [w p, 0x8baa579f00000000000000000000000000000000000000000000000000000000#256,
        w p, w hash, w len, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
      size [(64, wordBytes (w p))] g state substate rd) Failed := by
  gwstep
  ggo []
  have four : sub (add (4#256) (w p)) (w p) = w 4 := by
    rw [show (4#256) = w 4 by rfl, add_w, sub_w (by omega) (by omega), Nat.add_sub_cancel]
  rw [four]
  intro e h
  have fit : p + 4 ≤ e.memory.size := by
    rw [h.2.1]
    have := le_memSize' size (p + 32)
    omega
  obtain ⟨after, hr, stop, -, err, -⟩ :=
    revertGA (code := CODE) (pc := 0x4be) (start := w p) (size := w 4)
      (Nat.le_trans (by decide) hf)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by rw [extendMemory_of_le (by rw [w_toNat (by omega), w_toNat (by decide)]; exact fit)]
          exact Nat.zero_le _) e h.1
  exact ⟨after, hr, stop, by rw [err]; decide⟩

/-- A false return at the join point reaches the revert. -/
theorem issuerInvalid (hf : .shapella ≤ fork) (hp : 128 ≤ p) (hw : p < 2 ^ 32)
    (hg : 130 + growth size (p + 32) ≤ g) :
    HoareGA fork (Known CODE message 0x489
      [0, w hash, w len, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
      size [(64, wordBytes (w p))] g state substate rd) Failed := by
  issuerUntil 1203 []
  exact issuerRevert hf hp hw (by omega)

-- The failure paths consume different prefixes of the signature decoder.
set_option maxHeartbeats 3200000 in
/-- Invalid length, recovery byte or high s cannot reach the write. -/
theorem issuerBadFields (hf : .shapella ≤ fork) (ho : off < 2 ^ 32) (hl : len < 2 ^ 32)
    (bad : ¬(len = 65 ∧ (beAt message.data (off + 64) 1 = 27 ∨
      beAt message.data (off + 64) 1 = 28) ∧ beAt message.data (off + 32) 32 ≤ HALF_ORDER))
    (hg : 500 ≤ g) :
    HoareGA fork (Known CODE message 0x4f7 (0 :: 0 :: issuerTail issuer id hash off len)
      576 [(64, wordBytes (w 546))] g state substate .empty) Failed := by
  unfold issuerTail
  have growth' : growth 576 (546 + 32) = 3 := by decide
  unfold HALF_ORDER at bad
  have hbyte := beAt_div248 message.data (off + 64)
  have hv : beAt message.data (off + 64) 1 < 256 := beAt_lt _ _ _
  have hs := beAt32_lt message.data (off + 32)
  by_cases hn : len = 65
  · subst len
    by_cases v : beAt message.data (off + 64) 1 = 27
    · issuerUntil 1203 [getByte_zero_w, hbyte, v, isZero_zero, isZero_one,
        Nat.add_comm 32 off, Nat.add_comm 64 off]
      exact issuerRevert (p := 546) hf (by decide) (by decide) (by rw [growth']; omega)
    · by_cases v' : beAt message.data (off + 64) 1 = 28
      · issuerUntil 1203 [getByte_zero_w, hbyte, v', isZero_zero, isZero_one,
          Nat.add_comm 32 off, Nat.add_comm 64 off]
        exact issuerRevert (p := 546) hf (by decide) (by decide) (by rw [growth']; omega)
      · issuerUntil 1203 [getByte_zero_w, hbyte, and_255 hv, isZero_zero, isZero_one,
          Nat.add_comm 32 off, Nat.add_comm 64 off]
        exact issuerRevert (p := 546) hf (by decide) (by decide) (by rw [growth']; omega)
  · issuerUntil 1203 [isZero_zero]
    exact issuerRevert (p := 546) hf (by decide) (by decide) (by rw [growth']; omega)

end AuthorizationRevocationRegistry
