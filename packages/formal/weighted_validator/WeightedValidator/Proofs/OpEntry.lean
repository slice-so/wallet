import WeightedValidator.Proofs.Entry

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

-- Normalizing the dispatcher and tuple decoder takes over eighty opcode steps.
set_option maxHeartbeats 1800000 in
/-- The decoder passes the tuple's calldata offset and the supplied hash to validateUserOp. -/
theorem decodeOp {fork : Fork} (hfork : .shapella ≤ fork) {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {gas hash tail : Nat}
    (hsel : beAt message.data 0 32 / 2 ^ 224 = 0x97003203)
    (h4 : beAt message.data 4 32 = 64) (h36 : beAt message.data 36 32 = hash)
    (hcds : message.data.size = 356 + tail) (ht : tail < 2 ^ 62)
    (hg : 297 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas state substate .empty)
      (Known (codeWith imm) message 0x19df [w hash, w 68, w 0x108, w 0x97003203]
        96 [(64, wordBytes 128#256)] (gas - 297) state substate .empty) := by
  simp only [Nat.reducePow] at hsel
  validator_to [hsel, hcds, h4, h36]
  cnorm [h36]
  exact Triple.of_imp fun _ h => h

end WeightedValidator
