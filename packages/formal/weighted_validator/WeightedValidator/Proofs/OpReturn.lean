import WeightedValidator.Proofs.Return
import WeightedValidator.Proofs.Body

namespace WeightedValidator

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p : Nat}

variable {rd : ByteArray}

-- Each verifier has its own pair of jumps before the common stack cleanup.
set_option maxHeartbeats 1500000 in
private theorem selectOpWord (hf : .shapella ≤ fork) {gas : Nat} (hg : 150 ≤ gas) (batch ok : Bool)
    (a b c d e f g h i : U256) :
    HoareGA fork (Known (codeWith imm) message (if batch then 0x1bf9 else 0x1c2e)
      [w (if ok then 1 else 0), a, b, c, d, e, f, g, h, i, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] gas state substate rd)
      (KnownAny (codeWith imm) message 0x108 [w (if ok then 0 else 1), w 0x97003203]
        size [(64, wordBytes (w p))] state substate rd) := by
  cases batch <;> cases ok <;> simp only [Bool.false_eq_true, ite_false, ite_true] <;>
    validator_until 264 <;> exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- Both verifier returns produce the validation data word of validateUserOp. -/
theorem operationReturn (hf : .shapella ≤ fork) (hp : 128 ≤ p) (hu : p < 2 ^ 80) (batch ok : Bool)
    (a b c d e f g h i : U256) :
    Hoare fork (KnownAny (codeWith imm) message (if batch then 0x1bf9 else 0x1c2e)
      [w (if ok then 1 else 0), a, b, c, d, e, f, g, h, i, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] state substate rd)
      (fun evm => (evm.running = false ∧ evm.error = none ∧ evm.output = opWord ok ∧
        evm.state = state ∧ evm.substate = substate) ∨ Failed evm) := by
  refine Hoare.any_seq (Q := KnownAny (codeWith imm) message 0x108
    [w (if ok then 0 else 1), w 0x97003203] size [(64, wordBytes (w p))] state substate rd) ?_ ?_
  · exact any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h)
      (fun _ hg => selectOpWord hf hg batch ok a b c d e f g h i)
  refine any_of (cost := 200 + growth size (p + 32)) (fun _ _ h => h) ?_
  intro gas hg
  repeat (first | validator_store | validator_step)
  refine Triple.consequence (return_word (selector := w 0x97003203) hu) (fun _ h => h) ?_
  rintro evm ⟨stop, err, out, st, ss⟩
  exact ⟨stop, err, out.trans (wordBytes_w (by cases ok <;> decide)), st, ss⟩

end WeightedValidator
