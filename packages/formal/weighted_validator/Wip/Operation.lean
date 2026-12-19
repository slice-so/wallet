import WeightedValidator.Code
import WeightedValidator.Spec
import BytecodeLogic.Top

namespace WeightedValidator

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- An error-free validateUserOp preserves reads and can return success only for acceptsOp. -/
theorem op_sound {fork : Fork} (hfork : .dencun ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {op : PackedUserOperation} {hash : Nat}
    (hcode : message.code = CODE) (hdata : message.data = opCalldata op hash)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hsize : message.data.size < 2 ^ 61)
    (hrecover : PrecompileReady message state (toAddressMasked 1)) {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    ReadsAs stopped.state state ∧
      (stopped.output = opWord false ∨ stopped.output = opWord true ∧
        acceptsOp (verifierAnswers message state) state message.currentTarget message.caller
          message.blockEnv.chainId.toNat op hash) := by
  sorry

end WeightedValidator
