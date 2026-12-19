import AuthorizationRevocationRegistry.Proofs.Top
import AuthorizationRevocationRegistry.Proofs.Example

/-!
# The hypotheses of the end theorems hold together

`exampleMessage` in `exampleState` (`Example.lean`) meets the hypotheses that the `_runs` theorems
share (`runs_hypotheses`). The runs that those theorems give meet the hypotheses of the `_sound`
theorems and of `called` (`sound_hypotheses`; `revokeBySig_hypotheses` for `revokeBySig`, given an
ECDSA signature that authorizes the revocation), and the premises of `revoked_changes`,
`epoch_changes` and `revocation_stays`.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- The selector of call data that starts with the four bytes of `sel`. -/
theorem selector_append {sel : Nat} (hs : sel < 256 ^ 4) (tail : ByteArray) :
    selector (beBytes 4 sel ++ tail) = sel := by
  rw [selector, beAt_append_left (by rw [size_beBytes]; decide), beAt_beBytes,
    Nat.mod_eq_of_lt hs]

theorem selector_alone {sel : Nat} (hs : sel < 256 ^ 4) : selector (beBytes 4 sel) = sel := by
  rw [selector, beAt_beBytes, Nat.mod_eq_of_lt hs]

/-- No account of `exampleState` fails to give its code. -/
theorem example_reads (address : EthLib.Base.Address) :
    ∃ c, exampleState.getCode (exampleState.getAccount address).codeHash = .ok c := by
  rw [example_empty]
  exact ⟨.empty, by simp [TransactionState.getCode]⟩

/-- Every epoch of `exampleState` is 0. -/
theorem example_epoch (issuer : Nat) : epochOf exampleState exampleRegistry issuer = 0 := by
  unfold epochOf
  rw [example_slot]

/-- No identifier is revoked in `exampleState`. -/
theorem example_revoked (issuer id : Nat) :
    isRevoked exampleState exampleRegistry issuer id = false := by
  unfold isRevoked
  rw [example_slot]
  rfl

/-- For every call data and every word of gas, a message and a state meet the hypotheses that the
`_runs` theorems share: `exampleMessage` in `exampleState`, where no account holds code, every
epoch is 0 and no identifier is revoked. -/
theorem Proofs.runs_hypotheses {fork : Fork} (data : ByteArray) {gas : Nat} (hgas : gas < 2 ^ 256) :
    ∃ (message : Message fork) (state : TransactionState),
      message.code = CODE ∧ message.data = data ∧ message.value = 0 ∧
      precompileAddress fork message = none ∧
      PrecompileReady message state (toAddressMasked 1) ∧
      message.isStatic = false ∧
      (state.getAccountOptional message.currentTarget).isSome = true ∧
      message.depth + 1 ≤ STACK_DEPTH_LIMIT ∧ gas ≤ message.gas ∧ message.gas < 2 ^ 256 ∧
      message.blockEnv.chainId.toNat = 1 ∧ message.currentTarget = exampleRegistry ∧
      (∀ issuer, ¬HasCode state issuer) ∧
      (∀ issuer, ∃ c,
        state.getCode (state.getAccount (toAddressMasked (w issuer))).codeHash = .ok c) ∧
      (∀ issuer, epochOf state message.currentTarget issuer = 0) ∧
      (∀ issuer id, isRevoked state message.currentTarget issuer id = false) := by
  obtain ⟨hc, hd, hv, hp, hr, hs, ha, hdepth, hg, hw⟩ :=
    example_hypotheses (fork := fork) data hgas
  exact ⟨exampleMessage fork data gas, exampleState, hc, hd, hv, hp, hr, hs, ha, hdepth, hg, hw,
    rfl, rfl, example_no_code, fun _ => example_reads _, example_epoch, example_revoked⟩

/-- A canonical call of the example that runs is a run for the `_sound` theorems. -/
private theorem sound_of_runs {fork : Fork} {data : ByteArray} {sel : Nat}
    (hselector : selector data = sel) (hsize : data.size < 2 ^ 32)
    (runs : ∀ (message : Message fork) (state : TransactionState), message.code = CODE →
      message.data = data → message.value = 0 → precompileAddress fork message = none →
      message.isStatic = false →
      (state.getAccountOptional message.currentTarget).isSome = true →
      200000 ≤ message.gas → (∀ issuer, epochOf state message.currentTarget issuer = 0) →
      ∃ stopped : Evm fork Nat,
        (processMessage fork message state Substate.empty).map Subtype.val = .ok stopped ∧
        stopped.error = none) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat),
      message.code = CODE ∧ message.value = 0 ∧ precompileAddress fork message = none ∧
      selector message.data = sel ∧ message.data.size < 2 ^ 32 ∧
      PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none := by
  obtain ⟨message, state, hc, hd, hv, hp, hr, hs, ha, -, hg, -, -, -, -, -, he, -⟩ :=
    Proofs.runs_hypotheses (fork := fork) data (gas := 200000) (by decide)
  obtain ⟨stopped, hrun, herr⟩ := runs message state hc hd hv hp hs ha hg he
  exact ⟨message, state, .empty, stopped, hc, hv, hp, by rw [hd]; exact hselector,
    by rw [hd]; exact hsize, hr, hrun, herr⟩

/-- For each function other than `revokeBySig`, a message, a state and a run meet the hypotheses
of its `_sound` theorem and those of `called`: the canonical call of the function in
`exampleState`, with zero arguments and 200,000 gas, and the run that its `_runs` theorem
gives. -/
theorem Proofs.sound_hypotheses {fork : Fork} (hfork : .dencun ≤ fork) {sel : Nat}
    (hsel : sel ∈ SELECTORS) (hne : sel ≠ REVOKE_BY_SIG_SELECTOR) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat),
      message.code = CODE ∧ message.value = 0 ∧ precompileAddress fork message = none ∧
      selector message.data = sel ∧ message.data.size < 2 ^ 32 ∧
      PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none := by
  have hs : .shapella ≤ fork := Nat.le_trans (by decide) hfork
  have hstore := storeGas_le fork
  simp only [SELECTORS, List.mem_cons, List.not_mem_nil, or_false] at hsel
  rcases hsel with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · refine sound_of_runs (data := currentEpochCalldata 0) (selector_append (by decide) _)
      (by simp [currentEpochCalldata, size_beBytes, size_word]) ?_
    intro message state hc hd hv hp _ _ hg _
    obtain ⟨e, hr, he, -⟩ := Proofs.currentEpoch_runs (substate := .empty) hs hc hv hp hd
      (by decide) (Nat.le_trans (by decide) hg)
    exact ⟨e, hr, he⟩
  · refine sound_of_runs (data := beBytes 4 ADVANCE_EPOCH_SELECTOR) (selector_alone (by decide))
      (by simp [size_beBytes]) ?_
    intro message state hc hd hv hp hst ha hg hepoch
    obtain ⟨e, hr, he, -⟩ := Proofs.advanceEpoch_runs (substate := .empty) hs hc hv hp hd
      (by rw [hepoch]; decide) hst ha
      (by unfold advanceEpochGas; omega)
    exact ⟨e, hr, he⟩
  · exact absurd rfl hne
  · refine sound_of_runs (data := beBytes 4 EIP712_DOMAIN_SELECTOR) (selector_alone (by decide))
      (by simp [size_beBytes]) ?_
    intro message state hc hd hv hp _ _ hg _
    obtain ⟨e, hr, he, -⟩ := Proofs.eip712Domain_runs (substate := .empty) hfork hc hv hp hd
      (Nat.le_trans (by decide) hg)
    exact ⟨e, hr, he⟩
  · refine sound_of_runs (data := beBytes 4 REVOKE_TYPEHASH_SELECTOR)
      (selector_alone (by decide)) (by simp [size_beBytes]) ?_
    intro message state hc hd hv hp _ _ hg _
    obtain ⟨e, hr, he, -⟩ := Proofs.revokeTypehash_runs (substate := .empty) hs hc hv hp hd
      (Nat.le_trans (by decide) hg)
    exact ⟨e, hr, he⟩
  · refine sound_of_runs (data := revokeCalldata 0) (selector_append (by decide) _)
      (by simp [revokeCalldata, size_beBytes, size_word]) ?_
    intro message state hc hd hv hp hst ha hg _
    obtain ⟨e, hr, he, -⟩ := Proofs.revoke_runs (substate := .empty) hs hc hv hp hd (by decide)
      hst ha (by unfold revokeGas; omega)
    exact ⟨e, hr, he⟩
  · refine sound_of_runs (data := statusCalldata 0 0)
      (by rw [statusCalldata, ByteArray.append_assoc]; exact selector_append (by decide) _)
      (by simp [statusCalldata, size_beBytes, size_word]) ?_
    intro message state hc hd hv hp _ _ hg _
    obtain ⟨e, hr, he, -⟩ := Proofs.status_runs (substate := .empty) hs hc hv hp hd (by decide)
      (by decide) (Nat.le_trans (by decide) hg)
    exact ⟨e, hr, he⟩
  · refine sound_of_runs (data := revokedCalldata 0 0)
      (by rw [revokedCalldata, ByteArray.append_assoc]; exact selector_append (by decide) _)
      (by simp [revokedCalldata, size_beBytes, size_word]) ?_
    intro message state hc hd hv hp _ _ hg _
    obtain ⟨e, hr, he, -⟩ := Proofs.revoked_runs (substate := .empty) hs hc hv hp hd (by decide)
      (by decide) (Nat.le_trans (by decide) hg)
    exact ⟨e, hr, he⟩

/-- For `revokeBySig`, with an ECDSA signature that authorizes the revocation of `id` for `issuer`
at `exampleRegistry` on chain 1, a message, a state and a run meet the hypotheses of
`revokeBySig_sound` and those of `called`: the canonical call in `exampleState`, with 200,000
gas, and the run that `revokeBySig_runs` gives. -/
theorem Proofs.revokeBySig_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) {issuer id : Nat}
    {signature : ByteArray} (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256)
    (hauth : ecdsaAuthorizes issuer (digest 1 exampleRegistry.toU256.toNat issuer id)
      signature) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat),
      message.code = CODE ∧ message.value = 0 ∧ precompileAddress fork message = none ∧
      selector message.data = REVOKE_BY_SIG_SELECTOR ∧ message.data.size < 2 ^ 32 ∧
      PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none := by
  obtain ⟨message, state, hc, hd, hv, hp, hr, hs, ha, hdepth, hg, hw, hchain, htarget, hno,
      hread, -, -⟩ :=
    Proofs.runs_hypotheses (fork := fork) (revokeBySigCalldata issuer id signature) (gas := 200000)
      (by decide)
  have hstore := storeGas_le fork
  have hsig : signature.size < 2 ^ 31 := by rw [hauth.1]; decide
  obtain ⟨stopped, hrun, herr, -⟩ := Proofs.revokeBySig_runs (substate := .empty) hfork hc hv hp hd
    hissuer hid hr (hno issuer) (hread issuer) (by rw [hchain, htarget]; exact hauth) hs ha
    hdepth (by unfold revokeBySigGas; omega) hw
  refine ⟨message, state, .empty, stopped, hc, hv, hp, (signedSelector hd hsig).2, ?_, hr, hrun,
    herr⟩
  rw [hd]
  simp only [revokeBySigCalldata, ByteArray.size_append, size_beBytes, size_word,
    size_encodeBytes, padded, hauth.1]
  decide

/-- The premise of `revoked_changes` holds with its hypotheses: `revoke(0)` in `exampleState`
revokes an identifier that was not revoked. -/
theorem Proofs.revoked_changes_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat) (issuer id : Nat),
      message.code = CODE ∧ precompileAddress fork message = none ∧
      message.data.size < 2 ^ 32 ∧ PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      isRevoked stopped.state message.currentTarget issuer id ≠
        isRevoked state message.currentTarget issuer id := by
  obtain ⟨message, state, hc, hd, hv, hp, hr, hs, ha, -, hg, -, -, -, -, -, -, hnone⟩ :=
    Proofs.runs_hypotheses (fork := fork) (revokeCalldata 0) (gas := 200000) (by decide)
  have hstore := storeGas_le fork
  obtain ⟨stopped, hrun, herr, -, rev⟩ := Proofs.revoke_runs (substate := .empty) hfork hc hv hp hd
    (by decide) hs ha (by unfold revokeGas; omega)
  refine ⟨message, state, .empty, stopped, message.caller.toU256.toNat, 0, hc, hp, ?_, hr, hrun,
    herr, ?_⟩
  · rw [hd]
    simp [revokeCalldata, size_beBytes, size_word]
  · rw [rev.revoked, hnone]
    decide

/-- The premise of `epoch_changes` holds with its hypotheses: `advanceEpoch()` in `exampleState`
changes the caller's epoch. -/
theorem Proofs.epoch_changes_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat) (issuer : Nat),
      message.code = CODE ∧ precompileAddress fork message = none ∧
      message.data.size < 2 ^ 32 ∧ PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      epochOf stopped.state message.currentTarget issuer ≠
        epochOf state message.currentTarget issuer := by
  obtain ⟨message, state, hc, hd, hv, hp, hr, hs, ha, -, hg, -, -, -, -, -, hzero, -⟩ :=
    Proofs.runs_hypotheses (fork := fork) (beBytes 4 ADVANCE_EPOCH_SELECTOR) (gas := 200000)
      (by decide)
  have hstore := storeGas_le fork
  obtain ⟨stopped, hrun, herr, -, adv⟩ := Proofs.advanceEpoch_runs (substate := .empty) hfork hc
    hv hp hd (by rw [hzero]; decide) hs ha (by unfold advanceEpochGas; omega)
  refine ⟨message, state, .empty, stopped, message.caller.toU256.toNat, hc, hp, ?_, hr, hrun,
    herr, ?_⟩
  · rw [hd]
    simp [size_beBytes]
  · rw [adv.advanced]
    omega

/-- The premise of `revocation_stays` holds with its hypotheses: `currentEpoch(0)` in the state
that `revoke(0)` leaves from `exampleState`, where the caller's identifier 0 is revoked. -/
theorem Proofs.revocation_stays_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat) (issuer id : Nat),
      message.code = CODE ∧ precompileAddress fork message = none ∧
      message.data.size < 2 ^ 32 ∧ PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ isRevoked state message.currentTarget issuer id = true := by
  obtain ⟨hc, hd, hv, hp, hr, hs, ha, -, hg, -⟩ :=
    example_hypotheses (fork := fork) (revokeCalldata 0) (G := 200000) (by decide)
  have hstore := storeGas_le fork
  obtain ⟨first, -, -, -, rev⟩ := Proofs.revoke_runs (substate := .empty) hfork hc hv hp hd
    (by decide) hs ha (by unfold revokeGas; omega)
  obtain ⟨hc', hd', hv', hp', hr', -, -, -, hg', -⟩ :=
    example_hypotheses (fork := fork) (currentEpochCalldata 0) (G := 200000) (by decide)
  obtain ⟨stopped, hrun, herr, -⟩ := Proofs.currentEpoch_runs (state := first.state)
    (substate := .empty) hfork hc' hv' hp' hd' (by decide) (Nat.le_trans (by decide) hg')
  refine ⟨exampleMessage fork (currentEpochCalldata 0) 200000, first.state, .empty, stopped,
    (exampleMessage fork (revokeCalldata 0) 200000).caller.toU256.toNat, 0, hc', hp', ?_,
    ⟨hr'.1, ?_⟩, hrun, herr, rev.revoked⟩
  · rw [hd']
    simp [currentEpochCalldata, size_beBytes, size_word]
  · rw [← hr'.2]
    simp only [TransactionState.getAccount, rev.writes.accounts]

end AuthorizationRevocationRegistry
