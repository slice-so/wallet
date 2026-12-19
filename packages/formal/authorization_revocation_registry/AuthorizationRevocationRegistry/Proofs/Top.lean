import AuthorizationRevocationRegistry.Proofs.Views
import AuthorizationRevocationRegistry.Proofs.Typehash
import AuthorizationRevocationRegistry.Proofs.DomainBody
import AuthorizationRevocationRegistry.Proofs.NoValue
import AuthorizationRevocationRegistry.Proofs.Effects
import AuthorizationRevocationRegistry.Proofs.Signed

/-!
# Every call of the registry

What any call that ends with no error did (`called`), from the theorems of each function, and what
follows for the readings of a revocation and of an epoch (`revoked_changes`, `revocation_stays`,
`epoch_changes`). Two slots of the mappings are equal only by a collision of Keccak-256, which
the conclusions name as an alternative.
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

/-- What a call that ends with no error did: nothing to the state or the logs, or one of the
three effects. -/
theorem Proofs.called (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hprecompile : precompileAddress fork message = none)
    (hdata : message.data.size < 2 ^ 32)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    message.value = 0 ∧
      ((ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs) ∨
        (selector message.data = REVOKE_SELECTOR ∧
          Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
            message.caller.toU256.toNat (argument message.data 0)) ∨
        (selector message.data = REVOKE_BY_SIG_SELECTOR ∧
          Authorized message state (argument message.data 0) (argument message.data 1)
            (bytesArgument message.data 2) ∧
          Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
            (argument message.data 0) (argument message.data 1)) ∨
        (selector message.data = ADVANCE_EPOCH_SELECTOR ∧
          Advances state stopped.state substate.logs stopped.substate.logs message.currentTarget
            message.caller.toU256.toNat)) := by
  have hs : .shapella ≤ fork := Nat.le_trans (by decide) hfork
  have hvalue : message.value = 0 := by
    apply Classical.byContradiction
    intro hv
    exact Proofs.no_value hs hcode hv hprecompile hrun herr
  refine ⟨hvalue, ?_⟩
  have hm := (dispatched hs hcode hvalue hprecompile hrun herr).2
  simp only [SELECTORS, List.mem_cons, List.not_mem_nil, or_false] at hm
  rcases hm with h | h | h | h | h | h | h | h
  · exact .inl (Proofs.currentEpoch_sound hs hcode hvalue hprecompile h hrun herr).2.2.2
  · exact .inr (.inr (.inr ⟨h,
      (Proofs.advanceEpoch_sound hs hcode hvalue hprecompile h hrun herr).2⟩))
  · obtain ⟨-, -, -, ha, hr⟩ :=
      Proofs.revokeBySig_sound hs hcode hvalue hprecompile h hdata hrecover hrun herr
    exact .inr (.inr (.inl ⟨h, ha, hr⟩))
  · exact .inl (Proofs.eip712Domain_sound hfork hcode hvalue hprecompile h hrun herr).2
  · exact .inl (Proofs.revokeTypehash_sound hs hcode hvalue hprecompile h hrun herr).2
  · exact .inr (.inl ⟨h, (Proofs.revoke_sound hs hcode hvalue hprecompile h hrun herr).2.2⟩)
  · exact .inl (Proofs.status_sound hs hcode hvalue hprecompile h hrun herr).2.2.2
  · exact .inl (Proofs.revoked_sound hs hcode hvalue hprecompile h hrun herr).2.2.2

/-- The reading of a revocation changes only by a revocation at its slot, or by an advance of an
epoch whose slot is the revocation's. -/
theorem Proofs.revoked_changes (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hprecompile : precompileAddress fork message = none)
    (hdata : message.data.size < 2 ^ 32)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) {issuer id : Nat}
    (hchanged : isRevoked stopped.state message.currentTarget issuer id ≠
      isRevoked state message.currentTarget issuer id) :
    (selector message.data = REVOKE_SELECTOR ∧
        revokedSlot message.caller.toU256.toNat (argument message.data 0) =
          revokedSlot issuer id ∧
        isRevoked stopped.state message.currentTarget issuer id = true) ∨
      (selector message.data = REVOKE_BY_SIG_SELECTOR ∧
        revokedSlot (argument message.data 0) (argument message.data 1) =
          revokedSlot issuer id ∧
        Authorized message state (argument message.data 0) (argument message.data 1)
          (bytesArgument message.data 2) ∧
        isRevoked stopped.state message.currentTarget issuer id = true) ∨
      (selector message.data = ADVANCE_EPOCH_SELECTOR ∧
        epochSlot message.caller.toU256.toNat = revokedSlot issuer id) := by
  obtain ⟨-, ⟨h, -⟩ | ⟨hs, h⟩ | ⟨hs, ha, h⟩ | ⟨hs, h⟩⟩ :=
    Proofs.called hfork hcode hprecompile hdata hrecover hrun herr
  · exact absurd (isRevoked_of_readsAs h issuer id) hchanged
  · have hslot := (h.slot_of_changed hchanged).symm
    refine .inl ⟨hs, hslot, ?_⟩
    unfold isRevoked
    rw [← hslot]
    exact h.revoked
  · have hslot := (h.slot_of_changed hchanged).symm
    refine .inr (.inl ⟨hs, hslot, ha, ?_⟩)
    unfold isRevoked
    rw [← hslot]
    exact h.revoked
  · refine .inr (.inr ⟨hs, ?_⟩)
    apply Classical.byContradiction
    intro hne
    exact hchanged (h.revoked fun he => hne he.symm)

/-- A revocation stays, unless the call advances an epoch whose slot is the revocation's. -/
theorem Proofs.revocation_stays (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hprecompile : precompileAddress fork message = none)
    (hdata : message.data.size < 2 ^ 32)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) {issuer id : Nat}
    (hrevoked : isRevoked state message.currentTarget issuer id = true) :
    isRevoked stopped.state message.currentTarget issuer id = true ∨
      (selector message.data = ADVANCE_EPOCH_SELECTOR ∧
        epochSlot message.caller.toU256.toNat = revokedSlot issuer id) := by
  by_cases hc : isRevoked stopped.state message.currentTarget issuer id =
      isRevoked state message.currentTarget issuer id
  · exact .inl (hc.trans hrevoked)
  · rcases Proofs.revoked_changes hfork hcode hprecompile hdata hrecover hrun herr hc with
      ⟨-, -, h⟩ | ⟨-, -, -, h⟩ | h
    · exact .inl h
    · exact .inl h
    · exact .inr h

/-- The epoch of an issuer changes only by an advance at its slot, which adds one, or by a
revocation whose slot is the epoch's. -/
theorem Proofs.epoch_changes (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hprecompile : precompileAddress fork message = none)
    (hdata : message.data.size < 2 ^ 32)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) {issuer : Nat}
    (hchanged : epochOf stopped.state message.currentTarget issuer ≠
      epochOf state message.currentTarget issuer) :
    (selector message.data = ADVANCE_EPOCH_SELECTOR ∧
        epochSlot message.caller.toU256.toNat = epochSlot issuer ∧
        epochOf stopped.state message.currentTarget issuer =
          epochOf state message.currentTarget issuer + 1) ∨
      (selector message.data = REVOKE_SELECTOR ∧
        revokedSlot message.caller.toU256.toNat (argument message.data 0) = epochSlot issuer) ∨
      (selector message.data = REVOKE_BY_SIG_SELECTOR ∧
        revokedSlot (argument message.data 0) (argument message.data 1) = epochSlot issuer ∧
        Authorized message state (argument message.data 0) (argument message.data 1)
          (bytesArgument message.data 2)) := by
  obtain ⟨-, ⟨h, -⟩ | ⟨hs, h⟩ | ⟨hs, ha, h⟩ | ⟨hs, h⟩⟩ :=
    Proofs.called hfork hcode hprecompile hdata hrecover hrun herr
  · exact absurd (epochOf_of_readsAs h issuer) hchanged
  · refine .inr (.inl ⟨hs, ?_⟩)
    apply Classical.byContradiction
    intro hne
    exact hchanged (h.epoch fun he => hne he.symm)
  · refine .inr (.inr ⟨hs, ?_, ha⟩)
    apply Classical.byContradiction
    intro hne
    exact hchanged (h.epoch fun he => hne he.symm)
  · obtain ⟨hslot, hadd⟩ := h.slot_of_changed hchanged
    exact .inl ⟨hs, hslot.symm, hadd⟩

end AuthorizationRevocationRegistry
