import AuthorizationRevocationRegistry.Proofs.Enter
import AuthorizationRevocationRegistry.Proofs.NoFunction

/-!
# Lifting a storage-free view from its entry to a message
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {stopped : Evm fork Nat}

/-- The body returns the given bytes and keeps the entire state and substate. -/
def PureBody (message : Message fork) (sel cost : Nat) (out : ByteArray) : Prop :=
  ∀ {state : TransactionState} {substate : Substate} {gas : Nat}, cost ≤ gas →
    HoareGA fork (Known CODE message (entryPc sel) [w sel] 96 [(64, wordBytes (w 128))]
      gas state substate .empty)
      (fun e => e.running = false ∧ e.error = none ∧ e.output = out ∧
        e.state = state ∧ e.substate = substate)

variable {sel cost : Nat} {out : ByteArray}

/-- Every successful call returns the view result. -/
theorem PureBody.sound (body : PureBody message sel cost out)
    (hfork : .shapella ≤ fork) (hcode : message.code = CODE) (hv : message.value = 0)
    (hp : precompileAddress fork message = none)
    (hs : selector message.data = sel)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    stopped.output = out ∧ ReadsAs stopped.state state ∧
      stopped.substate.logs = substate.logs := by
  obtain ⟨hl, hm⟩ := dispatched hfork hcode hv hp hrun herr
  rw [hs] at hm
  let R := fun e : Evm fork Nat => e.running = false ∧ e.error = none ∧ e.output = out ∧
    e.state = state ∧ e.substate = substate
  have hk : Known CODE message 0 [] 0 [] message.gas state substate .empty
      (startFrame message state substate (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (at_startFrame hcode state substate)
  have ha := any_of (state := state) (substate := substate) (message := message)
    (cost := enterGas sel + cost) (R := R) (fun _ _ h => h)
    (fun g hg => Triple.seq (enter hfork hv hl hs hm (gas := g) (by omega)) (body (by omega)))
  obtain ⟨-, -, ho, he, hu⟩ := processMessage_of_safe (Q := R) hfork hv hp
    (Safe.of_any ha (fun _ h => Safe.of_stopped h.1 (fun _ => h)) ⟨_, hk⟩) hrun herr
  exact ⟨ho, he ▸ ReadsAs.refl state, by rw [hu]⟩

/-- The selector alone suffices for the view to run with its counted gas. -/
theorem PureBody.runs (body : PureBody message sel cost out)
    (hfork : .shapella ≤ fork) (hcode : message.code = CODE) (hv : message.value = 0)
    (hp : precompileAddress fork message = none) (hd : message.data = beBytes 4 sel)
    (hm : sel ∈ SELECTORS) (hs : sel < 256 ^ 4) (hg : enterGas sel + cost ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = out ∧ ReadsAs stopped.state state ∧
      stopped.substate.logs = substate.logs := by
  have hl : 4 ≤ (w message.data.size).toNat := by rw [hd, size_beBytes]; decide
  have he : selector message.data = sel := by rw [selector, hd, beAt_beBytes, Nat.mod_eq_of_lt hs]
  have h := Triple.seq (enter (state := state) (substate := substate) (gas := message.gas)
    hfork hv hl he hm (by omega)) (body (by omega))
  obtain ⟨e, ⟨herr, ho, heq, hu⟩, hr⟩ := processMessage_of_spec
    (state := state) (substate := substate) (Q := fun e => e.error = none ∧ e.output = out ∧
      e.state = state ∧ e.substate = substate) (HoareGA.toG h).toHoare (by simp [hv]) hp
    (by rw [startState_of_shapella hfork]; exact known_of_at_empty (at_startFrame hcode _ _))
  rw [rollbackOnError_of_error_eq_none herr] at hr
  exact ⟨e, hr, herr, ho, heq ▸ ReadsAs.refl state, by rw [hu]⟩

end AuthorizationRevocationRegistry
