import WeightedValidator.Proofs.Entry
import WeightedValidator.Spec

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size gas : Nat} {facts : List (Nat × ByteArray)} {rd : ByteArray}

/-- The zero threshold exit of _verifySorted. -/
theorem zeroThreshold (hfork : .shapella ≤ fork) (hg : 100 ≤ gas)
    (len offset bound account cfg : U256) (rest : List U256) (hroom : rest.length ≤ 1000) :
    HoareGA fork (Known (codeWith imm) message 0x29ae
      (0 :: len :: offset :: bound :: account :: cfg :: w 0x223b :: rest)
      size facts gas state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x223b (0 :: rest) size facts state substate rd e) := by
  repeat (first | (exact Triple.of_imp fun _ h => ⟨_, h⟩) | validator_step)

/-- Selection of the ERC-1271 word after _verifySorted returns a Boolean. -/
theorem selectWord (hg : 100 ≤ gas) (ok : Bool)
    (a b c d e f g : U256) :
    HoareGA fork (Known (codeWith imm) message 0x223b
      [w (if ok then 1 else 0), a, b, c, d, e, f, g, w 0x435, w 0xf551e2ee]
      size facts gas state substate rd)
      (KnownAny (codeWith imm) message 0x435
        [w ((if ok then 0x1626ba7e else 0xffffffff) * 2 ^ 224), w 0xf551e2ee]
        size facts state substate rd) := by
  cases ok <;> repeat (first | (exact Triple.of_imp fun _ h => ⟨_, h⟩) | validator_step)

end WeightedValidator
