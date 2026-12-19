import AuthorizationRevocationRegistry.Gas
import AuthorizationRevocationRegistry.Proofs.Hypotheses

/-!
# The canonical calls run, and the hypotheses hold together

End theorems, with those of `AuthorizationRevocationRegistry.lean`, whose hypotheses they share.

With the gas that `Gas.lean` counts, the canonical call of each function (`Spec.lean`) ends with
no error and has the function's result: `currentEpoch_runs`, `status_runs`, `revoked_runs`,
`revokeTypehash_runs`, `eip712Domain_runs`, `revoke_runs`, `revokeBySig_runs` (for the ECDSA
signature of an issuer that holds no code) and `advanceEpoch_runs`. They add these hypotheses:

- `hdata`: the call data is the canonical encoding of the function's arguments, which are within
  their types (`hissuer`, `hid`).
- `hgas`: the message has the gas counted for the function; `hword`: its gas is a word.
- `hstatic`, `haccount`: the frame may write, and the account that runs the code exists.
- `hroom`: the caller's epoch is below `2 ^ 64 - 1`.
- `hnocode`, `hread`, `hauth`: the issuer holds no code, the state gives the code of its account,
  and the signature is the issuer's ECDSA signature over the EIP-712 hash of the revocation.
- `hdepth`: the calls are not too deep for one more.

The hypotheses hold together: `runs_hypotheses` for those that the theorems above share,
`sound_hypotheses` and `revokeBySig_hypotheses` for those of the `_sound` theorems and of `called`,
and `revoked_changes_hypotheses`, `epoch_changes_hypotheses` and `revocation_stays_hypotheses` for
the premises of the three theorems about readings.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {stopped : Evm fork Nat}

/-! ## The views -/

/-- The canonical call of `currentEpoch(issuer)`, with `VIEW_GAS` gas at least, ends with no
error, returns the issuer's epoch, and keeps the state and the logs. -/
theorem currentEpoch_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {issuer : Nat} (hdata : message.data = currentEpochCalldata issuer)
    (hissuer : issuer < 2 ^ 160) (hgas : VIEW_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output = word (epochOf state message.currentTarget issuer) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.currentEpoch_runs hfork hcode hvalue hprecompile hdata hissuer hgas

/--
info: 'AuthorizationRevocationRegistry.currentEpoch_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms currentEpoch_runs

/-- The canonical call of `status(issuer, id)`, with `VIEW_GAS` gas at least, ends with no error,
returns whether the identifier is revoked and the issuer's epoch, and keeps the state and the
logs. -/
theorem status_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {issuer id : Nat} (hdata : message.data = statusCalldata issuer id)
    (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256) (hgas : VIEW_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output = statusOutput state message.currentTarget issuer id ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.status_runs hfork hcode hvalue hprecompile hdata hissuer hid hgas

/--
info: 'AuthorizationRevocationRegistry.status_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms status_runs

/-- The canonical call of `revoked(issuer, id)`, with `VIEW_GAS` gas at least, ends with no error,
returns whether the identifier is revoked, and keeps the state and the logs. -/
theorem revoked_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {issuer id : Nat} (hdata : message.data = revokedCalldata issuer id)
    (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256) (hgas : VIEW_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output =
        word (if isRevoked state message.currentTarget issuer id then 1 else 0) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.revoked_runs hfork hcode hvalue hprecompile hdata hissuer hid hgas

/--
info: 'AuthorizationRevocationRegistry.revoked_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revoked_runs

/-- The call of `REVOKE_TYPEHASH()`, with `TYPEHASH_GAS` gas at least, ends with no error,
returns the type hash, and keeps the state and the logs. -/
theorem revokeTypehash_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hdata : message.data = beBytes 4 REVOKE_TYPEHASH_SELECTOR)
    (hgas : TYPEHASH_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = word REVOKE_TYPEHASH ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.revokeTypehash_runs hfork hcode hvalue hprecompile hdata hgas

/--
info: 'AuthorizationRevocationRegistry.revokeTypehash_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revokeTypehash_runs

/-- The call of `eip712Domain()`, with `DOMAIN_GAS` gas at least, ends with no error, returns the
fields of the domain, and keeps the state and the logs. -/
theorem eip712Domain_runs (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hdata : message.data = beBytes 4 EIP712_DOMAIN_SELECTOR)
    (hgas : DOMAIN_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output =
        domainOutput message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.eip712Domain_runs hfork hcode hvalue hprecompile hdata hgas

/--
info: 'AuthorizationRevocationRegistry.eip712Domain_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms eip712Domain_runs

/-! ## The functions that write -/

/-- The canonical call of `revoke(id)`, in a frame that may write and with `revokeGas fork` gas at
least, ends with no error, returns nothing, and revokes the identifier for the caller. -/
theorem revoke_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {id : Nat} (hdata : message.data = revokeCalldata id) (hid : id < 2 ^ 256)
    (hstatic : message.isStatic = false)
    (haccount : (state.getAccountOptional message.currentTarget).isSome = true)
    (hgas : revokeGas fork ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = .empty ∧
      Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
        message.caller.toU256.toNat id :=
  Proofs.revoke_runs hfork hcode hvalue hprecompile hdata hid hstatic haccount hgas

/--
info: 'AuthorizationRevocationRegistry.revoke_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revoke_runs

/-- The canonical call of `revokeBySig(issuer, id, signature)` with the ECDSA signature of an
issuer that holds no code, in a frame that may write, with room for one more call and
`revokeBySigGas fork` gas at least, ends with no error, returns nothing, and revokes the
identifier for the issuer. -/
theorem revokeBySig_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    {issuer id : Nat} {signature : ByteArray}
    (hdata : message.data = revokeBySigCalldata issuer id signature)
    (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hnocode : ¬HasCode state issuer)
    (hread : ∃ c, state.getCode (state.getAccount (toAddressMasked (w issuer))).codeHash = .ok c)
    (hauth : ecdsaAuthorizes issuer
      (digest message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat issuer id)
      signature)
    (hstatic : message.isStatic = false)
    (haccount : (state.getAccountOptional message.currentTarget).isSome = true)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hgas : revokeBySigGas fork ≤ message.gas) (hword : message.gas < 2 ^ 256) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = .empty ∧
      Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
        issuer id :=
  Proofs.revokeBySig_runs hfork hcode hvalue hprecompile hdata hissuer hid hrecover hnocode hread
    hauth hstatic haccount hdepth hgas hword

/--
info: 'AuthorizationRevocationRegistry.revokeBySig_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revokeBySig_runs

/-- The call of `advanceEpoch()` by a caller whose epoch is below `2 ^ 64 - 1`, in a frame that may
write and with `advanceEpochGas fork` gas at least, ends with no error, returns the epoch it
reaches, and advances the caller's epoch. -/
theorem advanceEpoch_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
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
        message.caller.toU256.toNat :=
  Proofs.advanceEpoch_runs hfork hcode hvalue hprecompile hdata hroom hstatic haccount hgas

/--
info: 'AuthorizationRevocationRegistry.advanceEpoch_runs' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms advanceEpoch_runs

/-! ## The hypotheses hold together -/

/-- For every call data and every word of gas, a message and a state meet the hypotheses that
the theorems above share: `exampleMessage` in `exampleState` (`Proofs/Example.lean`), on chain 1,
where the registry's account exists, no account holds code, every epoch is 0 and no identifier is
revoked. -/
theorem runs_hypotheses {fork : Fork} (data : ByteArray) {gas : Nat} (hgas : gas < 2 ^ 256) :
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
      (∀ issuer id, isRevoked state message.currentTarget issuer id = false) :=
  Proofs.runs_hypotheses data hgas

/--
info: 'AuthorizationRevocationRegistry.runs_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms runs_hypotheses

/-- For each function other than `revokeBySig`, a message, a state and a run meet the hypotheses
of its `_sound` theorem and those of `called`: the canonical call of the function in
`exampleState`, with zero arguments and 200,000 gas, and the run that its `_runs` theorem
gives. -/
theorem sound_hypotheses {fork : Fork} (hfork : .dencun ≤ fork) {sel : Nat}
    (hsel : sel ∈ SELECTORS) (hne : sel ≠ REVOKE_BY_SIG_SELECTOR) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat),
      message.code = CODE ∧ message.value = 0 ∧ precompileAddress fork message = none ∧
      selector message.data = sel ∧ message.data.size < 2 ^ 32 ∧
      PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none :=
  Proofs.sound_hypotheses hfork hsel hne

/--
info: 'AuthorizationRevocationRegistry.sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms sound_hypotheses

/-- For `revokeBySig`, with an ECDSA signature that authorizes the revocation of `id` for
`issuer` at `exampleRegistry` on chain 1, a message, a state and a run meet the hypotheses of
`revokeBySig_sound` and those of `called`: the canonical call in `exampleState`, with 200,000 gas,
and the run that `revokeBySig_runs` gives. `Proofs/Example.lean` checks one such signature as it
builds. -/
theorem revokeBySig_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) {issuer id : Nat}
    {signature : ByteArray} (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256)
    (hauth : ecdsaAuthorizes issuer (digest 1 exampleRegistry.toU256.toNat issuer id)
      signature) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat),
      message.code = CODE ∧ message.value = 0 ∧ precompileAddress fork message = none ∧
      selector message.data = REVOKE_BY_SIG_SELECTOR ∧ message.data.size < 2 ^ 32 ∧
      PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none :=
  Proofs.revokeBySig_hypotheses hfork hissuer hid hauth

/--
info: 'AuthorizationRevocationRegistry.revokeBySig_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revokeBySig_hypotheses

/-- The premise of `revoked_changes` holds with its hypotheses: `revoke(0)` in `exampleState`
revokes an identifier that was not revoked. -/
theorem revoked_changes_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat) (issuer id : Nat),
      message.code = CODE ∧ precompileAddress fork message = none ∧
      message.data.size < 2 ^ 32 ∧ PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      isRevoked stopped.state message.currentTarget issuer id ≠
        isRevoked state message.currentTarget issuer id :=
  Proofs.revoked_changes_hypotheses hfork

/--
info: 'AuthorizationRevocationRegistry.revoked_changes_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revoked_changes_hypotheses

/-- The premise of `epoch_changes` holds with its hypotheses: `advanceEpoch()` in `exampleState`
changes the caller's epoch. -/
theorem epoch_changes_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat) (issuer : Nat),
      message.code = CODE ∧ precompileAddress fork message = none ∧
      message.data.size < 2 ^ 32 ∧ PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      epochOf stopped.state message.currentTarget issuer ≠
        epochOf state message.currentTarget issuer :=
  Proofs.epoch_changes_hypotheses hfork

/--
info: 'AuthorizationRevocationRegistry.epoch_changes_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms epoch_changes_hypotheses

/-- The premise of `revocation_stays` holds with its hypotheses: `currentEpoch(0)` in the state
that `revoke(0)` leaves from `exampleState`, where the caller's identifier 0 is revoked. -/
theorem revocation_stays_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat) (issuer id : Nat),
      message.code = CODE ∧ precompileAddress fork message = none ∧
      message.data.size < 2 ^ 32 ∧ PrecompileReady message state (toAddressMasked 1) ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ isRevoked state message.currentTarget issuer id = true :=
  Proofs.revocation_stays_hypotheses hfork

/--
info: 'AuthorizationRevocationRegistry.revocation_stays_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revocation_stays_hypotheses

end AuthorizationRevocationRegistry
