import AuthorizationRevocationRegistry.Proofs.Enter
import AuthorizationRevocationRegistry.Proofs.NoFunction
import AuthorizationRevocationRegistry.Proofs.RevokeBySig
import AuthorizationRevocationRegistry.Proofs.AdvanceBody
import AuthorizationRevocationRegistry.Gas

/-!
# `revoke` and `advanceEpoch` at the message boundary

A call that ends with no error ran the function its selector names, and its write was allowed:
the function's effect is the one `Revokes` or `Advances` states (`Spec.lean`). The canonical call,
in a frame that may write and with the gas of `Gas.lean`, ends with no error.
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

/-- A call that ends with no error ran the function that its selector names, from its first
instruction. -/
theorem writeEntry {sel : Nat} {Q : Evm fork Nat → Prop}
    (hf : .shapella ≤ fork) (hc : message.code = CODE) (hv : message.value = 0)
    (hp : precompileAddress fork message = none) (hs : selector message.data = sel)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none)
    (body : ∀ g e, Known CODE message (entryPc sel) [w sel] 96 [(64, wordBytes (w 128))]
      g state substate .empty e → Safe message.gas (processRunner fork message.gas) Q e) :
    Q stopped := by
  obtain ⟨len, mem⟩ := dispatched hf hc hv hp hrun herr
  rw [hs] at mem
  have hk : Known CODE message 0 [] 0 [] message.gas state substate .empty
      (startFrame message state substate (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (at_startFrame hc state substate)
  refine processMessage_of_safe hf hv hp ?_ hrun herr
  refine Safe.of_any (known_any (cost := enterGas sel)
    (fun _ hg => enter hf hv len hs mem hg)) ?_ ⟨_, hk⟩
  exact fun e ⟨g, h⟩ => body g e h

/-- Every successful call of `revoke` has the specified effects. -/
theorem Proofs.revoke_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = REVOKE_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    36 ≤ message.data.size ∧ stopped.output = .empty ∧
      Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
        message.caller.toU256.toNat (argument message.data 0) := by
  have hsize := called_size hfork hcode hvalue hprecompile hrun herr
  refine writeEntry (Q := fun stopped =>
      36 ≤ message.data.size ∧ stopped.output = .empty ∧
        Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
          message.caller.toU256.toNat (argument message.data 0))
    hfork hcode hvalue hprecompile hselector hrun herr ?_
  intro g e hk
  by_cases hd : viewSizeTest message.data 32 = 1
  · have len := viewSizeEnough (by decide : 32 < 2 ^ 255) hsize hd
    exact safe_of_store (extra := 3970 + storeGas fork) (revokeBody hfork hd (by omega))
      (fun _ h => ⟨h.1, len, h.2.2⟩) (fun _ _ h => h) hk
  · exact writeFailure (cost := 120) (fun _ hg => revokeShort hfork hd hg) hk

/-- Every successful call of `advanceEpoch` has the specified effects. -/
theorem Proofs.advanceEpoch_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = ADVANCE_EPOCH_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    stopped.output =
        word (epochOf state message.currentTarget message.caller.toU256.toNat + 1) ∧
      Advances state stopped.state substate.logs stopped.substate.logs message.currentTarget
        message.caller.toU256.toNat := by
  refine writeEntry (Q := fun stopped =>
      stopped.output =
          word (epochOf state message.currentTarget message.caller.toU256.toNat + 1) ∧
        Advances state stopped.state substate.logs stopped.substate.logs message.currentTarget
          message.caller.toU256.toNat)
    hfork hcode hvalue hprecompile hselector hrun herr ?_
  intro g e hk
  by_cases room : epochOf state message.currentTarget message.caller.toU256.toNat < 2 ^ 64 - 1
  · exact safe_of_store (extra := 9500 + storeGas fork) (advanceBody hfork (by omega) room)
      (fun _ h => ⟨h.1, h.2.2⟩) (fun _ _ h => h) hk
  · have full : epochOf state message.currentTarget message.caller.toU256.toNat = 2 ^ 64 - 1 := by
      unfold epochOf at *
      omega
    exact writeFailure (cost := 9500 + storeGas fork)
      (fun _ hg => advancePanic hfork hg full) hk

/-- A message that may write storage, with the gas of the dispatcher and of the function, runs the
function to its end. -/
theorem writeRun {sel cost : Nat} {Q : Evm fork Nat → Prop}
    (hf : .shapella ≤ fork) (hc : message.code = CODE) (hv : message.value = 0)
    (hp : precompileAddress fork message = none) (hs : selector message.data = sel)
    (len : 4 ≤ (w message.data.size).toNat) (mem : sel ∈ SELECTORS)
    (can : CanStore message state) (hg : enterGas sel + cost ≤ message.gas)
    (body : ∀ g, cost ≤ g → HoareG fork (Known CODE message (entryPc sel) [w sel] 96
      [(64, wordBytes (w 128))] g state substate .empty)
      (fun e => (Stuck e ∧ ¬CanStore message state) ∨
        e.running = false ∧ e.error = none ∧ Q e)) :
    ∃ e : Evm fork Nat, (processMessage fork message state substate).map Subtype.val = .ok e ∧
      e.error = none ∧ Q e := by
  have run := Triple.seq (enter (state := state) (substate := substate) (gas := message.gas)
    hf hv len hs mem (by omega)).toG (body _ (by omega))
  obtain ⟨e, ⟨err, result⟩, hr⟩ := processMessage_of_spec
    (state := state) (substate := substate) (Q := fun e => e.error = none ∧ Q e)
    (Triple.consequence (HoareG.toHoare run) (fun _ a => a)
      (fun _ h => h.elim (fun bad => False.elim (bad.2 can)) id))
    (by simp [hv]) hp
    (by rw [startState_of_shapella hf]; exact known_of_at_empty (at_startFrame hc _ _))
  rw [rollbackOnError_of_error_eq_none err] at hr
  exact ⟨e, hr, err, result⟩

/-- The canonical call of `revoke` runs with the counted gas. -/
theorem Proofs.revoke_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {id : Nat} (hdata : message.data = revokeCalldata id) (hid : id < 2 ^ 256)
    (hstatic : message.isStatic = false)
    (haccount : (state.getAccountOptional message.currentTarget).isSome = true)
    (hgas : revokeGas fork ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = .empty ∧
      Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
        message.caller.toU256.toNat id := by
  have hs : selector message.data = REVOKE_SELECTOR := by
    rw [hdata, selector, revokeCalldata, beAt_append_left (by rw [size_beBytes]; decide),
      beAt_beBytes, Nat.mod_eq_of_lt (by decide)]
  have len : message.data.size = 36 := by
    rw [hdata, revokeCalldata, ByteArray.size_append, size_beBytes, size_word]
  have hd : viewSizeTest message.data 32 = 1 := by rw [viewSizeTest, len]; decide
  have ha : argument message.data 0 = id := by
    rw [hdata, argument, revokeCalldata, beAt_append_right (by rw [size_beBytes]; decide),
      size_beBytes, show 4 + 32 * 0 - 4 = 0 by decide, beAt_word, Nat.mod_eq_of_lt hid]
  refine writeRun (cost := 3970 + storeGas fork) (Q := fun e => e.output = .empty ∧
    Revokes state e.state substate.logs e.substate.logs message.currentTarget
      message.caller.toU256.toNat id) hfork hcode hvalue hprecompile hs
    (by rw [len]; decide) (by decide) ⟨hstatic, haccount⟩
    (by unfold revokeGas at hgas
        rw [show enterGas REVOKE_SELECTOR = 140 by decide]
        omega) ?_
  intro g hg
  rw [← ha]
  exact revokeBody hfork hd hg

/-- The canonical call of `advanceEpoch` runs with the counted gas. -/
theorem Proofs.advanceEpoch_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hdata : message.data = beBytes 4 ADVANCE_EPOCH_SELECTOR)
    (hroom : epochOf state message.currentTarget message.caller.toU256.toNat < 2 ^ 64 - 1)
    (hstatic : message.isStatic = false)
    (haccount : (state.getAccountOptional message.currentTarget).isSome = true)
    (hgas : advanceEpochGas fork ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output =
        word (epochOf state message.currentTarget message.caller.toU256.toNat + 1) ∧
      Advances state stopped.state substate.logs stopped.substate.logs message.currentTarget
        message.caller.toU256.toNat := by
  have hs : selector message.data = ADVANCE_EPOCH_SELECTOR := by
    rw [hdata, selector, beAt_beBytes, Nat.mod_eq_of_lt (by decide)]
  exact writeRun (cost := 9500 + storeGas fork) (Q := fun e =>
    e.output = word (epochOf state message.currentTarget message.caller.toU256.toNat + 1) ∧
    Advances state e.state substate.logs e.substate.logs message.currentTarget
      message.caller.toU256.toNat) hfork hcode hvalue hprecompile hs
    (by rw [hdata, size_beBytes]; decide) (by decide) ⟨hstatic, haccount⟩
    (by unfold advanceEpochGas at hgas
        rw [show enterGas ADVANCE_EPOCH_SELECTOR = 141 by decide]
        omega) (fun _ hg => advanceBody hfork hg hroom)

end AuthorizationRevocationRegistry
