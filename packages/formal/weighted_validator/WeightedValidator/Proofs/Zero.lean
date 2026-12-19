import WeightedValidator.Proofs.Body
import WeightedValidator.Proofs.Return
import BytecodeLogic.Top

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

/-- With the pointer left by the digest, a zero threshold returns refusal within 1000 gas. -/
theorem zeroExit {fork : Fork} (hf : .shapella ≤ fork) {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {gas : Nat}
    (hg : 1000 ≤ gas) (len hash sender bound : U256) :
    HoareGA fork (Known (codeWith imm) message 0x29ae
      [0, len, w 132, bound, message.caller.toU256, 0, 0x223b#256, bound,
       0, 0, len, w 132, hash, sender, 0x435#256, w 0xf551e2ee]
      384 [(64, wordBytes (w 384))] gas state substate .empty)
      (fun e => e.running = false ∧ e.error = none ∧ e.output = messageWord false ∧
        e.state = state ∧ e.substate = substate) := by
  validator_until 1077
  refine encodeResult false (p := 384) (by decide) (by decide)
    (Nat.le_trans (by decide : 200 + growth 384 (384 + 32) ≤ 300) ?_)
  omega

end WeightedValidator
