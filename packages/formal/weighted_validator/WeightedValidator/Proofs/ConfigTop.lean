import WeightedValidator.Proofs.ConfigSteps

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

/-- Lift the counted run to arbitrary gas by monotonicity. The exact run also proves that
a failed guard really executes REVERT when given enough gas. -/
theorem decidesOfRun {budget : Nat} {valid : Prop} {effect : TransactionState → Prop}
    (hf : .shapella ≤ fork) (hc : message.code = codeWith imm) (hv : message.value = 0)
    (hp : precompileAddress fork message = none)
    (run : ∀ g, budget ≤ g → HoareG fork (Known (codeWith imm) message 0 [] 0 [] g s ss .empty)
      (Result valid effect)) :
    Decides message s ss budget valid effect := by
  constructor
  · intro stopped hr ok
    refine processMessage_of_safe (Q := fun e => valid ∧ e.output = .empty ∧ effect e.state)
      hf hv hp ?_ hr ok
    let start : Evm fork Nat := startFrame message s ss (GasMeter.start message.gas message.reservoir)
    have hk : Known (codeWith imm) message 0 [] 0 [] message.gas s ss .empty start :=
      known_of_at_empty (at_startFrame hc _ _)
    obtain ⟨z, steps, halt, post⟩ :=
      run (message.gas + budget) (by omega) _ (Known.addGas hk)
    intro within last finish good
    obtain ⟨e, he, rfl, done⟩ := reaches_low steps budget start rfl within finish good
    refine Safe.of_stopped (Q := fun z => valid ∧ z.output = .empty ∧ effect z.state) (by simpa using halt) ?_ he last done good
    intro err
    rcases post with ⟨-, bad⟩ | ⟨valid, -, out, changes⟩
    · change e.error = some .revert at bad
      simp [err] at bad
    · exact ⟨valid, out, changes⟩
  · intro hg
    obtain ⟨e, post, ran⟩ := processMessage_of_spec (state := s) (substate := ss)
      (Q := fun z => (¬valid ∧ z.error = some .revert) ∨
        (valid ∧ z.error = none ∧ z.output = .empty ∧ effect z.state))
      (run _ hg).toHoare (by simp [hv]) hp
      (by rw [startState_of_shapella hf]; exact known_of_at_empty (at_startFrame hc _ _))
    refine ⟨_, ran, ?_⟩
    rcases post with ⟨bad, err⟩ | ⟨valid, ok, out, changes⟩
    · exact .inl ⟨bad, (error_rollbackOnError _ _).trans err⟩
    · rw [rollbackOnError_of_error_eq_none ok]
      exact .inr ⟨valid, ok, out, changes⟩

end WeightedValidator.Config
