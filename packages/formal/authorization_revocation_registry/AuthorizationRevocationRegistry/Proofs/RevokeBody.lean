import BytecodeLogic.Addresses
import AuthorizationRevocationRegistry.Proofs.RevokeCore
import AuthorizationRevocationRegistry.Proofs.ViewShapes

/-! # The direct call and the authorized suffix of the signed call
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 Address)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState} {ss : Substate}
  {gas size p issuer id : Nat} {rd : ByteArray} {x y z : U256}

local macro "writeUntil " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; gstep))

-- The decoder and both jumps to the subroutine normalize the stack after each step.
set_option maxHeartbeats 1500000 in
/-- A successful size test supplies the argument and CALLER to the shared subroutine. -/
theorem revokeBody (hf : .shapella ≤ fork) (hd : viewSizeTest message.data 32 = 1)
    (hg : 3970 + storeGas fork ≤ gas) :
    HoareG fork (Known CODE message 0x1dc [w REVOKE_SELECTOR] 96 [(64, wordBytes (w 128))]
      gas state ss .empty)
      (fun e => (Stuck e ∧ ¬CanStore message state) ∨
        RevokeDone message state ss message.caller.toU256.toNat (argument message.data 0) e) := by
  let id := argument message.data 0
  have pre : HoareGA fork (Known CODE message 0x1dc [w REVOKE_SELECTOR] 96
      [(64, wordBytes (w 128))] gas state ss .empty)
      (Known CODE message 0x655 [w id, w message.caller.toU256.toNat, w 0x4da, w id,
        w 0x101, w REVOKE_SELECTOR] 96 [(64, wordBytes (w 128))] (gas - 111) state ss .empty) := by
    unfold viewSizeTest at hd
    writeUntil 2302
    rw [hd]
    writeUntil 1621
    rw [loadWord_eq, show w message.caller.toU256.toNat = message.caller.toU256 by
      apply BitVec.eq_of_toNat_eq; exact w_toNat (BitVec.isLt _)]
    exact Triple.of_imp fun _ h => h
  exact Triple.seq pre.toG (revokeFinish hf (address_lt _)
    (beAt32_lt message.data 4) (by decide) (.inl rfl) (by omega))

/-- The decoder reverts when its signed size test fails. -/
theorem revokeShort (hf : .shapella ≤ fork) (hd : viewSizeTest message.data 32 ≠ 1)
    (hg : 120 ≤ gas) :
    HoareGA fork (Known CODE message 0x1dc [w REVOKE_SELECTOR] 96 [(64, wordBytes (w 128))]
      gas state ss .empty) Failed := by
  replace hd := viewSizeFails hd
  unfold viewSizeTest at hd
  writeUntil 2302
  rw [hd]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

/-- After signature authorization the two arguments come from the saved stack. -/
theorem revokeBySigBody (hf : .shapella ≤ fork) (hi : issuer < 2 ^ 160)
    (hid : id < 2 ^ 256) (hs : 96 ≤ size) (hg : 3871 + storeGas fork ≤ gas) :
    HoareG fork (Known CODE message 0x4bf
      [x, y, z, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
      size [(64, wordBytes (w p))] gas state ss rd)
      (fun e => (Stuck e ∧ ¬CanStore message state) ∨
        RevokeDone message state ss issuer id e) := by
  have pre : HoareGA fork (Known CODE message 0x4bf
      [x, y, z, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
      size [(64, wordBytes (w p))] gas state ss rd)
      (Known CODE message 0x655
        [w id, w issuer, w 0x4c9, x, y, z, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        size [(64, wordBytes (w p))] (gas - 21) state ss rd) := by
    ggoto []
  exact Triple.seq pre.toG (revokeFinish hf hi hid hs (.inr ⟨x, y, z, rfl⟩) (by omega))

end AuthorizationRevocationRegistry
