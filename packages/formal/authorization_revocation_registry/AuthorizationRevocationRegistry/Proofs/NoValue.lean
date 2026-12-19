import AuthorizationRevocationRegistry.Proofs.Steps
import BytecodeLogic.Value
import BytecodeLogic.SlotWords

/-!
# Calls with value

Every function refuses value: the first test of the code reverts a message whose value is not 0,
from any state, so no such call ends with no error.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {stopped : Evm fork Nat}

private theorem valued (hfork : .shapella ≤ fork) (hv : message.value ≠ 0) {gas : Nat}
    (hg : 100 ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty) Failed := by
  have ht : isZero message.value = 0 := by simpa [isZero] using hv
  gstep; gstep; gstep; gstep; gstep; gstep
  rw [ht]
  ggo []
  exact emptyRevert (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

/-- A call with value does not end with no error. -/
theorem Proofs.no_value (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value ≠ 0) (hprecompile : precompileAddress fork message = none)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped) :
    stopped.error ≠ none := by
  intro herr
  refine processMessage_of_safe_entered (Q := fun _ => False) hprecompile ?_ hrun herr
  intro entry entrySubstate
  have hk : Known CODE message 0 [] 0 [] message.gas entry entrySubstate .empty
      (startFrame message entry entrySubstate (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (at_startFrame hcode entry entrySubstate)
  exact Safe.of_any (any_of (cost := 100) (R := Failed) (fun _ _ h => h)
    (fun _ hg => valued hfork hvalue hg)) (fun _ h => Safe.of_failed h) ⟨_, hk⟩

end AuthorizationRevocationRegistry
