import AuthorizationRevocationRegistry.Proofs.EnterStart
import BytecodeLogic.Top
import BytecodeLogic.SlotWords

/-!
# Calls that reach either empty revert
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

private theorem shortData (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    (hsize : (w message.data.size).toNat < 4) (hg : 68 ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty) Failed := by
  have ht : lessThan (w message.data.size) (w 4) = 1 := by
    simp only [lessThan, show (w 4).toNat = 4 by decide, ite_eq_left hsize]
  gstep; gstep; gstep; gstep; gstep; gstep
  rw [hv]
  ggo [ht]
  exact emptyRevert (Nat.le_trans (by decide) hfork) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Both sides of the split run every comparison with a symbolic selector.
set_option maxHeartbeats 1500000 in
private theorem unmatched (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    (hsize : 4 ≤ (w message.data.size).toNat) (hn : selector message.data ∉ SELECTORS)
    (hg : 190 ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty) Failed := by
  refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
  have hb : selector message.data < 256 ^ 4 := beAt_lt _ _ _
  simp [SELECTORS, CURRENT_EPOCH_SELECTOR, ADVANCE_EPOCH_SELECTOR, REVOKE_BY_SIG_SELECTOR,
    EIP712_DOMAIN_SELECTOR, REVOKE_TYPEHASH_SELECTOR, REVOKE_SELECTOR, STATUS_SELECTOR,
    REVOKED_SELECTOR] at hn
  by_cases h : selector message.data < 0x8a732227 <;> ggo [] <;>
    exact emptyRevert (Nat.le_trans (by decide) hfork) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE])

/-- A successful call passes the length test and matches a selector. -/
theorem dispatched (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    4 ≤ (w message.data.size).toNat ∧ selector message.data ∈ SELECTORS := by
  apply Classical.byContradiction
  intro hn
  refine processMessage_of_safe (Q := fun _ => False) hfork hvalue hprecompile ?_ hrun herr
  have hk : Known CODE message 0 [] 0 [] message.gas state substate .empty
      (startFrame message state substate (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (at_startFrame hcode state substate)
  refine Safe.of_any (any_of (cost := 190) (R := Failed) (fun _ _ h => h) ?_)
    (fun _ h => Safe.of_failed h) ⟨_, hk⟩
  intro g hg
  by_cases h : 4 ≤ (w message.data.size).toNat
  · exact unmatched hfork hvalue h (fun hm => hn ⟨h, hm⟩) hg
  · exact shortData hfork hvalue (by omega) (by omega)

/-- Short call data and unknown selectors cannot end without an error. -/
theorem Proofs.no_function (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hnone : message.data.size < 4 ∨ selector message.data ∉ SELECTORS)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped) :
    stopped.error ≠ none := by
  intro herr
  obtain ⟨hs, hm⟩ := dispatched hfork hcode hvalue hprecompile hrun herr
  rcases hnone with h | h
  · rw [w_toNat (by omega)] at hs
    omega
  · exact h hm

/-- A call that ends with no error has at least the four bytes of a selector. -/
theorem called_size (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) : 4 ≤ message.data.size := by
  apply Classical.byContradiction
  intro h
  exact Proofs.no_function hfork hcode hvalue hprecompile (.inl (by omega)) hrun herr

end AuthorizationRevocationRegistry
