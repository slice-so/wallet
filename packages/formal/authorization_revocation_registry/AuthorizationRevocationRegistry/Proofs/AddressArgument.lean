import AuthorizationRevocationRegistry.Proofs.ViewShapes

/-!
# The storage view decoders

The size test and the address test each have an empty revert path.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

local macro "viewUntil " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; gstep))

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {gas : Nat}

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The size test rejects the call for `currentEpoch`. -/
theorem currentEpochShort (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 32 ≠ 1)
    (hg : 148 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x89 CURRENT_EPOCH_SELECTOR)
      Failed := by
  unfold viewStart
  replace hs := viewSizeFails hs
  unfold viewSizeTest at hs
  viewUntil 1872
  rw [hs]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The address has nonzero high bits for `currentEpoch`. -/
theorem currentEpochDirty (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 32 = 1)
    (ha : ¬argument message.data 0 < 2 ^ 160)
    (hg : 148 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x89 CURRENT_EPOCH_SELECTOR)
      Failed := by
  unfold viewStart
  unfold viewSizeTest at hs
  ggo []
  rw [hs]
  ggo []
  rw [viewAddress, ite_eq_right ha]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The decoder puts the arguments on the stack for `currentEpoch`. -/
theorem currentEpochDecode (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 32 = 1)
    (ha : argument message.data 0 < 2 ^ 160)
    (hg : 148 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x89 CURRENT_EPOCH_SELECTOR)
      (Known CODE message 0x97
        [w (argument message.data 0),
          w 0xc8, w CURRENT_EPOCH_SELECTOR] 96 [(64, wordBytes (w 128))]
        (gas - 148) state substate .empty) := by
  unfold viewStart
  unfold viewSizeTest at hs
  ggo []
  rw [hs]
  ggo []
  rw [viewAddress, ite_eq_left ha]
  viewUntil 151
  simp only [loadWord_eq]
  exact Triple.of_imp fun _ h => h

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The size test rejects the call for `status`. -/
theorem statusShort (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 64 ≠ 1)
    (hg : 168 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x1ef STATUS_SELECTOR)
      Failed := by
  unfold viewStart
  replace hs := viewSizeFails hs
  unfold viewSizeTest at hs
  viewUntil 2326
  rw [hs]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The address has nonzero high bits for `status`. -/
theorem statusDirty (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 64 = 1)
    (ha : ¬argument message.data 0 < 2 ^ 160)
    (hg : 168 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x1ef STATUS_SELECTOR)
      Failed := by
  unfold viewStart
  unfold viewSizeTest at hs
  ggo []
  rw [hs]
  ggo []
  rw [viewAddress, ite_eq_right ha]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The decoder puts the arguments on the stack for `status`. -/
theorem statusDecode (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 64 = 1)
    (ha : argument message.data 0 < 2 ^ 160)
    (hg : 168 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x1ef STATUS_SELECTOR)
      (Known CODE message 0x1fd
        [w (argument message.data 1), w (argument message.data 0),
          w 0x24d, w STATUS_SELECTOR] 96 [(64, wordBytes (w 128))]
        (gas - 168) state substate .empty) := by
  unfold viewStart
  unfold viewSizeTest at hs
  ggo []
  rw [hs]
  ggo []
  rw [viewAddress, ite_eq_left ha]
  viewUntil 509
  simp only [loadWord_eq]
  exact Triple.of_imp fun _ h => h

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The size test rejects the call for `revoked`. -/
theorem revokedShort (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 64 ≠ 1)
    (hg : 168 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x26d REVOKED_SELECTOR)
      Failed := by
  unfold viewStart
  replace hs := viewSizeFails hs
  unfold viewSizeTest at hs
  viewUntil 2326
  rw [hs]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The address has nonzero high bits for `revoked`. -/
theorem revokedDirty (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 64 = 1)
    (ha : ¬argument message.data 0 < 2 ^ 160)
    (hg : 168 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x26d REVOKED_SELECTOR)
      Failed := by
  unfold viewStart
  unfold viewSizeTest at hs
  ggo []
  rw [hs]
  ggo []
  rw [viewAddress, ite_eq_right ha]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Stepping both decoder jumps normalizes the stack and gas at each instruction.
set_option maxHeartbeats 1000000 in
/-- The decoder puts the arguments on the stack for `revoked`. -/
theorem revokedDecode (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 64 = 1)
    (ha : argument message.data 0 < 2 ^ 160)
    (hg : 168 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x26d REVOKED_SELECTOR)
      (Known CODE message 0x27b
        [w (argument message.data 1), w (argument message.data 0),
          w 0x297, w REVOKED_SELECTOR] 96 [(64, wordBytes (w 128))]
        (gas - 168) state substate .empty) := by
  unfold viewStart
  unfold viewSizeTest at hs
  ggo []
  rw [hs]
  ggo []
  rw [viewAddress, ite_eq_left ha]
  viewUntil 635
  simp only [loadWord_eq]
  exact Triple.of_imp fun _ h => h

end AuthorizationRevocationRegistry
