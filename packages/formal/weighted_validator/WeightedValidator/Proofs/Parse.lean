import WeightedValidator.Proofs.Body

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/-- The nonzero threshold branch up to _approvalEnds at arbitrary gas. -/
theorem enterParseAny (hf : .shapella ≤ fork)
    (len bound hash sender threshold : U256) (hn : threshold ≠ 0) :
    Hoare fork (KnownAny (codeWith imm) message 0x29ae
      [threshold, len, w 132, bound, message.caller.toU256, 0, w 0x223b, bound,
       threshold, 0, len, w 132, hash, sender, w 0x435, w 0xf551e2ee]
      384 [(64, wordBytes 384#256)] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2e33
        [len, w 132, w 0x29c8, 0, 0, threshold, len, w 132, bound, message.caller.toU256,
         0, w 0x223b, bound, threshold, 0, len, w 132, hash, sender, w 0x435, w 0xf551e2ee]
        384 [(64, wordBytes 384#256)] state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hn' : sub 0 threshold ≠ 0 := by simp [sub]; exact hn
  validator_until 11827
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- Both loops, allocation and the shared return normalize the stack and memory facts.
set_option maxHeartbeats 1000000 in
/-- For an empty signature both passes of _approvalEnds are empty. The zero count
returns false from _verifySorted. -/
theorem emptyParse (hf : .shapella ≤ fork)
    (bound hash sender threshold : U256) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e33
        [0, w 132, 0x29c8#256, 0, 0, threshold, 0, w 132, bound, message.caller.toU256,
         0, 0x223b#256, bound, threshold, 0, 0, w 132, hash, sender, w 0x435, w 0xf551e2ee]
        384 [(64, wordBytes 384#256)] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x223b
        [0, bound, threshold, 0, 0, w 132, hash, sender, w 0x435, w 0xf551e2ee]
        416 [(64, wordBytes 416#256)] state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 500) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  validator_until 8763
  exact Triple.of_imp fun _ h => ⟨_, h.mono (by simp)⟩

end WeightedValidator
