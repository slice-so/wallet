import AuthorizationRevocationRegistry.Proofs.CurrentEpoch
import AuthorizationRevocationRegistry.Proofs.Status
import AuthorizationRevocationRegistry.Proofs.Revoked
import AuthorizationRevocationRegistry.Proofs.NoFunction
import AuthorizationRevocationRegistry.Proofs.Enter
import AuthorizationRevocationRegistry.Gas

/-!
# Storage views at the message boundary

An error-free call passes both tests. Canonical calls run with the shared gas bound.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {stopped : Evm fork Nat}

private theorem viewSound {sel n : Nat} {out : ByteArray}
    (hfork : .shapella ≤ fork) (hcode : message.code = CODE) (hv : message.value = 0)
    (hp : precompileAddress fork message = none)
    (hsel : selector message.data = sel) (hm : sel ∈ SELECTORS)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) (hn : n < 2 ^ 255)
    (short : viewSizeTest message.data n ≠ 1 → ∀ {g}, 5000 ≤ g →
      HoareGA fork (viewStart message state substate g (entryPc sel) sel) Failed)
    (dirty : viewSizeTest message.data n = 1 → ¬argument message.data 0 < 2 ^ 160 →
      ∀ {g}, 5000 ≤ g →
      HoareGA fork (viewStart message state substate g (entryPc sel) sel) Failed)
    (body : viewSizeTest message.data n = 1 → argument message.data 0 < 2 ^ 160 →
      ∀ {g}, 5000 ≤ g → HoareGA fork (viewStart message state substate g (entryPc sel) sel)
        (viewResult state substate out)) :
    4 + n ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      stopped.output = out ∧ ReadsAs stopped.state state ∧
      stopped.substate.logs = substate.logs := by
  let Q := fun e : Evm fork Nat => 4 + n ≤ message.data.size ∧
    argument message.data 0 < 2 ^ 160 ∧ e.output = out ∧ ReadsAs e.state state ∧
    e.substate.logs = substate.logs
  let R := fun e : Evm fork Nat => e.running = false ∧ (e.error = none → Q e)
  have hk := known_of_at_empty (at_startFrame hcode state substate)
  have hs := called_size hfork hcode hv hp hrun herr
  refine processMessage_of_safe (Q := Q) hfork hv hp ?_ hrun herr
  refine Safe.of_any (any_of (cost := enterGas sel + 5000) (R := R)
    (fun _ _ h => h) ?_) (fun _ h => Safe.of_stopped h.1 h.2) ⟨_, hk⟩
  intro g hg
  refine Triple.seq (enter hfork hv (dispatched hfork hcode hv hp hrun herr).1 hsel hm (gas := g)
    (by omega)) ?_
  have fail : ∀ e : Evm fork Nat, Failed e → R e :=
    fun _ h => ⟨h.1, fun he => False.elim (h.2 he)⟩
  by_cases ht : viewSizeTest message.data n = 1
  · by_cases ha : argument message.data 0 < 2 ^ 160
    · refine Triple.consequence (body ht ha (g := g - enterGas sel) (by omega))
        (fun _ h => h) ?_
      exact fun _ h => ⟨h.1, fun _ => ⟨viewSizeEnough hn hs ht, ha, h.2.2⟩⟩
    · exact Triple.consequence (dirty ht ha (g := g - enterGas sel) (by omega))
        (fun _ h => h) fail
  · exact Triple.consequence (short ht (g := g - enterGas sel) (by omega))
      (fun _ h => h) fail

private theorem viewRuns {sel : Nat} {out : ByteArray}
    (hfork : .shapella ≤ fork) (hcode : message.code = CODE) (hv : message.value = 0)
    (hp : precompileAddress fork message = none) (hs : 4 ≤ (w message.data.size).toNat)
    (hsel : selector message.data = sel) (hm : sel ∈ SELECTORS)
    (hg : enterGas sel + 5000 ≤ message.gas)
    (body : ∀ {g}, 5000 ≤ g → HoareGA fork
      (viewStart message state substate g (entryPc sel) sel) (viewResult state substate out)) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = out ∧ ReadsAs stopped.state state ∧
      stopped.substate.logs = substate.logs := by
  have h := Triple.seq (enter (state := state) (substate := substate) (gas := message.gas)
    hfork hv hs hsel hm (by omega)) (body (by omega))
  obtain ⟨e, hq, hr⟩ := processMessage_of_spec (state := state) (substate := substate)
    (Q := fun e => e.error = none ∧ e.output = out ∧ ReadsAs e.state state ∧
      e.substate.logs = substate.logs) (HoareGA.toG h).toHoare (by simp [hv]) hp
    (by rw [startState_of_shapella hfork]; exact known_of_at_empty (at_startFrame hcode _ _))
  rw [rollbackOnError_of_error_eq_none hq.1] at hr
  exact ⟨e, hr, hq⟩

/-- Every successful call of `currentEpoch` passes decoding and returns the stored result. -/
theorem Proofs.currentEpoch_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = CURRENT_EPOCH_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    36 ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      stopped.output = word (epochOf state message.currentTarget (argument message.data 0)) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  exact viewSound (n := 32)
    (out := word (epochOf state message.currentTarget (argument message.data 0)))
    hfork hcode hvalue hprecompile hselector (by decide) hrun herr (by decide)
    (fun hs _ hg => currentEpochShort hfork hs (by omega))
    (fun hs ha _ hg => currentEpochDirty hfork hs ha (by omega))
    (fun hs ha _ hg => currentEpochBody hfork hs ha hg)

/-- Every successful call of `status` passes decoding and returns the stored result. -/
theorem Proofs.status_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = STATUS_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    68 ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      stopped.output = statusOutput state message.currentTarget (argument message.data 0)
        (argument message.data 1) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  exact viewSound (n := 64)
    (out := statusOutput state message.currentTarget (argument message.data 0)
          (argument message.data 1))
    hfork hcode hvalue hprecompile hselector (by decide) hrun herr (by decide)
    (fun hs _ hg => statusShort hfork hs (by omega))
    (fun hs ha _ hg => statusDirty hfork hs ha (by omega))
    (fun hs ha _ hg => statusBody hfork hs ha hg)

/-- Every successful call of `revoked` passes decoding and returns the stored result. -/
theorem Proofs.revoked_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = REVOKED_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    68 ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      stopped.output = word (if isRevoked state message.currentTarget (argument message.data 0)
        (argument message.data 1) then 1 else 0) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  exact viewSound (n := 64)
    (out := word (if isRevoked state message.currentTarget (argument message.data 0)
          (argument message.data 1) then 1 else 0))
    hfork hcode hvalue hprecompile hselector (by decide) hrun herr (by decide)
    (fun hs _ hg => revokedShort hfork hs (by omega))
    (fun hs ha _ hg => revokedDirty hfork hs ha (by omega))
    (fun hs ha _ hg => revokedBody hfork hs ha hg)

/-- A canonical call of `currentEpoch` returns the stored result with `VIEW_GAS`. -/
theorem Proofs.currentEpoch_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {issuer : Nat} (hdata : message.data = currentEpochCalldata issuer)
    (hissuer : issuer < 2 ^ 160) (hgas : VIEW_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output = word (epochOf state message.currentTarget issuer) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  have hl : message.data.size = 36 := by
    simp [hdata, currentEpochCalldata, size_beBytes, size_word]
  have hs : selector message.data = CURRENT_EPOCH_SELECTOR := by
    rw [selector, hdata, currentEpochCalldata, beAt_append_left (by simp [size_beBytes]),
      beAt_beBytes]
    decide
  have ha : argument message.data 0 = issuer := by
    change beAt message.data 4 32 = issuer
    rw [hdata, currentEpochCalldata, beAt_append_right (by simp [size_beBytes]),
      size_beBytes, show 4 - 4 = 0 by decide, beAt_word, Nat.mod_eq_of_lt (by omega)]
  have ht : viewSizeTest message.data 32 = 1 := by rw [viewSizeTest, hl]; decide
  refine viewRuns hfork hcode hvalue hprecompile (by rw [hl]; decide) hs (by decide)
    (Nat.le_trans (by decide) hgas) ?_
  intro g hg
  rw [← ha]
  exact currentEpochBody hfork ht (by rw [ha]; exact hissuer) hg

/-- A canonical call of `status` returns the stored result with `VIEW_GAS`. -/
theorem Proofs.status_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {issuer id : Nat} (hdata : message.data = statusCalldata issuer id)
    (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256) (hgas : VIEW_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output = statusOutput state message.currentTarget issuer id ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  have hl : message.data.size = 68 := by
    simp [hdata, statusCalldata, size_beBytes, size_word]
  have hs : selector message.data = STATUS_SELECTOR := by
    rw [selector, hdata, statusCalldata, beAt_append_left (by simp [size_beBytes, size_word]),
      beAt_append_left (by simp [size_beBytes]),
      beAt_beBytes]
    decide
  have ha : argument message.data 0 = issuer := by
    change beAt message.data 4 32 = issuer
    rw [hdata, statusCalldata, beAt_append_left (by simp [size_beBytes, size_word]),
      beAt_append_right (by simp [size_beBytes]),
      size_beBytes, show 4 - 4 = 0 by decide, beAt_word, Nat.mod_eq_of_lt (by omega)]
  have hb : argument message.data 1 = id := by
    change beAt message.data 36 32 = id
    rw [hdata, statusCalldata, beAt_append_right (by simp [size_beBytes, size_word]),
      ByteArray.size_append, size_beBytes, size_word, show 36 - (4 + 32) = 0 by decide,
      beAt_word, Nat.mod_eq_of_lt hid]
  have ht : viewSizeTest message.data 64 = 1 := by rw [viewSizeTest, hl]; decide
  refine viewRuns hfork hcode hvalue hprecompile (by rw [hl]; decide) hs (by decide)
    (Nat.le_trans (by decide) hgas) ?_
  intro g hg
  rw [← ha, ← hb]
  exact statusBody hfork ht (by rw [ha]; exact hissuer) hg

/-- A canonical call of `revoked` returns the stored result with `VIEW_GAS`. -/
theorem Proofs.revoked_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {issuer id : Nat} (hdata : message.data = revokedCalldata issuer id)
    (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256) (hgas : VIEW_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output =
        word (if isRevoked state message.currentTarget issuer id then 1 else 0) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  have hl : message.data.size = 68 := by
    simp [hdata, revokedCalldata, size_beBytes, size_word]
  have hs : selector message.data = REVOKED_SELECTOR := by
    rw [selector, hdata, revokedCalldata, beAt_append_left (by simp [size_beBytes, size_word]),
      beAt_append_left (by simp [size_beBytes]),
      beAt_beBytes]
    decide
  have ha : argument message.data 0 = issuer := by
    change beAt message.data 4 32 = issuer
    rw [hdata, revokedCalldata, beAt_append_left (by simp [size_beBytes, size_word]),
      beAt_append_right (by simp [size_beBytes]),
      size_beBytes, show 4 - 4 = 0 by decide, beAt_word, Nat.mod_eq_of_lt (by omega)]
  have hb : argument message.data 1 = id := by
    change beAt message.data 36 32 = id
    rw [hdata, revokedCalldata, beAt_append_right (by simp [size_beBytes, size_word]),
      ByteArray.size_append, size_beBytes, size_word, show 36 - (4 + 32) = 0 by decide,
      beAt_word, Nat.mod_eq_of_lt hid]
  have ht : viewSizeTest message.data 64 = 1 := by rw [viewSizeTest, hl]; decide
  refine viewRuns hfork hcode hvalue hprecompile (by rw [hl]; decide) hs (by decide)
    (Nat.le_trans (by decide) hgas) ?_
  intro g hg
  rw [← ha, ← hb]
  exact revokedBody hfork ht (by rw [ha]; exact hissuer) hg

end AuthorizationRevocationRegistry
