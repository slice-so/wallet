import CompositeKeyVerifier.Code
import CompositeKeyVerifier.Proofs.Low
import BytecodeLogic.Top

/-!
# From the start of the code to `processMessage`

`processMessage_of_safe_start`: `processMessage_of_safe` (`BytecodeLogic/Top.lean`) for a message
to `CODE`, from a property of every known frame of `CODE` at its start.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork}

/-- `processMessage_of_safe` from a property of every frame of the code at its start: a message
to `CODE` with no value and no precompile, that ends with no error, ends in a frame of `Q` when
every known frame of `CODE` at 0, with empty memory, stack and return data, the message's state
and substate and any gas, is `Safe` for `Q` under every runner. -/
theorem processMessage_of_safe_start (hfork : .shapella ≤ fork) {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {Q : Evm fork Nat → Prop}
    (hcode : message.code = CODE) (hvalue : message.value = 0)
    (hprecompile : precompileAddress fork message = none)
    (h : ∀ (bound : Nat) (runChild : MessageRunner fork Nat bound) (evm : Evm fork Nat),
      KnownAny CODE message 0 [] 0 [] state substate .empty evm → Safe bound runChild Q evm)
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) : Q stopped :=
  processMessage_of_safe hfork hvalue hprecompile
    (h _ _ _ ⟨_, known_of_at_empty (at_startFrame hcode state substate)⟩) hrun herr

end CompositeKeyVerifier
