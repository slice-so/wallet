import BytecodeLogic.Top

/-!
# Messages that move value

A message that moves value starts its frame from the state after the move, with the substate of
the move. `processMessage_of_safe_entered` is `processMessage_of_safe` for a message with or
without value: `Safe` of the start frame from every state and substate.
-/

namespace BytecodeLogic

open EthLib.Base (Fork)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

variable {fork : Fork}

/-- A message with no precompile that ends with no error ends in a frame of `Q`, when every run
of its start frame, from any state and substate, that ends with no error ends in `Q`. -/
theorem processMessage_of_safe_entered {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {Q : Evm fork Nat → Prop}
    (hprecompile : precompileAddress fork message = none)
    (h : ∀ entry entrySubstate, Safe message.gas (processRunner fork message.gas) Q
      (startFrame message entry entrySubstate (GasMeter.start message.gas message.reservoir)))
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) : Q stopped := by
  have ended : ∀ {entry : State.TransactionState} {entrySubstate : Substate},
      (runFrame (step fork) (step_decreases fork) message.gas
        (processRunner fork (Meter := Nat) message.gas)
        (startFrame message entry entrySubstate (GasMeter.start message.gas message.reservoir))
        (Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _))).map (rollbackOnError state) =
        .ok stopped → Q stopped := by
    intro entry entrySubstate hrun
    cases hr : runFrame (step fork) (step_decreases fork) message.gas
        (processRunner fork (Meter := Nat) message.gas)
        (startFrame message entry entrySubstate (GasMeter.start message.gas message.reservoir))
        (Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) with
    | error e =>
      rw [hr] at hrun
      cases hrun
    | ok last =>
      rw [hr] at hrun
      have hs : rollbackOnError state last = stopped := Except.ok.inj hrun
      have hl : last.error = none := by rw [← error_rollbackOnError state last, hs]; exact herr
      rw [rollbackOnError_of_error_eq_none hl] at hs
      subst hs
      exact h _ _ _ _ hr hl
  by_cases transfers : message.shouldTransferValue = true ∧ message.value ≠ 0
  · cases hp : processMessage (Meter := Nat) fork message state substate with
    | error e =>
      rw [hp] at hrun
      cases hrun
    | ok frame =>
      obtain ⟨movedState, moved⟩ := moveEther_of_processMessage_eq_ok transfers hp
      have hmap := processMessage_map_val_value (Meter := Nat) (state := state)
        (substate := substate) (meter := GasMeter.start message.gas message.reservoir)
        (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) transfers moved hprecompile rfl
      rw [hmap] at hrun
      exact ended hrun
  · have hmap := processMessage_map_val (Meter := Nat) (state := state) (substate := substate)
      (meter := GasMeter.start message.gas message.reservoir)
      (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) transfers hprecompile rfl
    rw [hmap] at hrun
    exact ended hrun

end BytecodeLogic
