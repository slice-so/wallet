import BytecodeLogic.Safe

/-!
# From runs of the frame to `processMessage`

`Safe` of the frame that a message starts, under the runner and the bound that `processMessage`
uses, says how the message ends when it ends with no error: `processMessage` runs that frame, and
a frame that stopped with no error is not rolled back, so it is the frame that ends the message,
with its state and substate (`processMessage_of_safe`).
-/

namespace BytecodeLogic

open EthLib.Base (Fork)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

variable {fork : Fork}

/-- From Shapella the message starts from the state it is given: no target is touched first. -/
theorem startState_of_shapella (hfork : .shapella ≤ fork) (message : Message fork)
    (state : State.TransactionState) : startState fork message state = state := by
  have : ¬fork < .paris := fun h => absurd (Nat.lt_of_le_of_lt hfork h) (by decide)
  simp [startState, this]

/-- The rollback keeps the error of the frame. -/
theorem error_rollbackOnError (snapshot : State.TransactionState) (evm : Evm fork Nat) :
    (rollbackOnError snapshot evm).error = evm.error := by
  unfold rollbackOnError
  split <;> rfl

/-- A message with no value and no precompile that ends with no error ends in a frame of `Q`, when
every run of its start frame under `processMessage`'s runner that ends with no error ends in `Q`.
That frame is the stopped frame of the run, not rolled back. -/
theorem processMessage_of_safe (hfork : .shapella ≤ fork) {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {Q : Evm fork Nat → Prop}
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (h : Safe message.gas (processRunner fork message.gas) Q
      (startFrame message state substate (GasMeter.start message.gas message.reservoir)))
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) : Q stopped := by
  have hmap := processMessage_map_val (Meter := Nat) (state := state) (substate := substate)
    (meter := GasMeter.start message.gas message.reservoir)
    (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) (by rw [hvalue]; simp) hprecompile
    rfl
  rw [hmap, startState_of_shapella hfork] at hrun
  cases hr : runFrame (step fork) (step_decreases fork) message.gas
      (processRunner fork (Meter := Nat) message.gas)
      (startFrame message state substate (GasMeter.start message.gas message.reservoir))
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
    exact h _ _ hr hl

end BytecodeLogic
