import AuthorizationRevocationRegistry.Code
import AuthorizationRevocationRegistry.CodeHash
import AuthorizationRevocationRegistry.Spec
import AuthorizationRevocationRegistry.Assumptions
import AuthorizationRevocationRegistry.Gas
import AuthorizationRevocationRegistry.Runs

/-!
# `AuthorizationRevocationRegistry`'s runtime bytecode, run by EthLib's interpreter

The end theorems, about a message call to `CODE` (`Code.lean`) as EthLib's `processMessage` runs
it, with gas counted as a natural number. They hold at every fork from Shapella, the first with
PUSH0; those about `eip712Domain` and about every call hold from Dencun, the first with MCOPY.

This file states what a call that ends with no error did, at any gas:

- `called`: the call moved no value, and it left the state and the logs as they were, or it was
  `revoke`, `revokeBySig` or `advanceEpoch` with the effect that `Revokes` or `Advances` states
  (`Spec.lean`), for `revokeBySig` with a signature that authorizes it (`Authorized`,
  `Assumptions.lean`).
- `revoked_changes`, `revocation_stays`, `epoch_changes`: what follows for what the registry reads
  as a revocation and as an epoch.
- `no_value`, `no_function`: a call with value, with data shorter than a selector, or with a
  selector of no function, ends with an error.
- `currentEpoch_sound`, `status_sound`, `revoked_sound`, `revokeTypehash_sound`,
  `eip712Domain_sound`, `revoke_sound`, `revokeBySig_sound`, `advanceEpoch_sound`: what a call of
  each function returns and changes.

`Runs.lean` states that the canonical call of each function, with the gas of `Gas.lean`, ends with
no error, and that the hypotheses of the theorems hold together.

The theorems share these hypotheses:

- `hfork`: the fork is Shapella or later, or Dencun or later.
- `hcode`: the message runs the code.
- `hvalue`: the message moves no value.
- `hprecompile`: the message's code address is no precompile.
- `hselector`: the call data starts with the function's selector (`selector`, `Spec.lean`).
- `hdata`: the call data is shorter than `2 ^ 32` bytes.
- `hrecover`: the transaction runs ECRECOVER at address 1, which holds no code.
- `hrun`, `herr`: the run of the message ends, with no error.

A state reads as another (`ReadsAs`) when it has the same account, storage and transient storage
at every address, and the same code at every code hash.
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

/-! ## Every call -/

/-- What a call did. A call that ends with no error moved no value. It left a state that reads as
the one it started from and the logs it started with, or it was `revoke`, which revokes the
identifier of its argument for the caller; `revokeBySig`, with a signature that authorizes the
revocation, which revokes the identifier for the issuer; or `advanceEpoch`, which advances the
caller's epoch. -/
theorem called (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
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
            message.caller.toU256.toNat)) :=
  Proofs.called hfork hcode hprecompile hdata hrecover hrun herr

/--
info: 'AuthorizationRevocationRegistry.called' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms called

/-- What changes a revocation. Over a call that ends with no error, what the registry reads as
the revocation of `id` for `issuer` (`isRevoked`) changes only by `revoke`, or by `revokeBySig`
with a signature that authorizes it, at the slot of that revocation, which leave it revoked; or by
`advanceEpoch` for a caller whose epoch is kept at that slot. Two slots are Keccak-256 hashes of
their arguments: slots of different arguments are equal only by a collision. -/
theorem revoked_changes (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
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
        epochSlot message.caller.toU256.toNat = revokedSlot issuer id) :=
  Proofs.revoked_changes hfork hcode hprecompile hdata hrecover hrun herr hchanged

/--
info: 'AuthorizationRevocationRegistry.revoked_changes' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revoked_changes

/-- A revocation stays. Over a call that ends with no error, an identifier that is revoked for
an issuer stays revoked, unless the call is `advanceEpoch` for a caller whose epoch is kept at the
slot of that revocation, a collision of Keccak-256. -/
theorem revocation_stays (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hprecompile : precompileAddress fork message = none)
    (hdata : message.data.size < 2 ^ 32)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) {issuer id : Nat}
    (hrevoked : isRevoked state message.currentTarget issuer id = true) :
    isRevoked stopped.state message.currentTarget issuer id = true ∨
      (selector message.data = ADVANCE_EPOCH_SELECTOR ∧
        epochSlot message.caller.toU256.toNat = revokedSlot issuer id) :=
  Proofs.revocation_stays hfork hcode hprecompile hdata hrecover hrun herr hrevoked

/--
info: 'AuthorizationRevocationRegistry.revocation_stays' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revocation_stays

/-- What changes an epoch. Over a call that ends with no error, the epoch that the registry reads
for `issuer` (`epochOf`) changes only by `advanceEpoch` for a caller whose epoch is kept at the
issuer's slot, which adds one; or by `revoke`, or `revokeBySig` with a signature that authorizes
it, of a revocation kept at that slot, a collision of Keccak-256. -/
theorem epoch_changes (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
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
          (bytesArgument message.data 2)) :=
  Proofs.epoch_changes hfork hcode hprecompile hdata hrecover hrun herr hchanged

/--
info: 'AuthorizationRevocationRegistry.epoch_changes' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms epoch_changes

/-- No function takes value: a call that moves value ends with an error. -/
theorem no_value (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value ≠ 0) (hprecompile : precompileAddress fork message = none)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped) :
    stopped.error ≠ none :=
  Proofs.no_value hfork hcode hvalue hprecompile hrun

/--
info: 'AuthorizationRevocationRegistry.no_value' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms no_value

/-- A call whose data is shorter than a selector, or whose selector is that of none of the eight
functions (`SELECTORS`), ends with an error. -/
theorem no_function (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hnone : message.data.size < 4 ∨ selector message.data ∉ SELECTORS)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped) :
    stopped.error ≠ none :=
  Proofs.no_function hfork hcode hvalue hprecompile hnone hrun

/--
info: 'AuthorizationRevocationRegistry.no_function' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms no_function

/-! ## The views -/

/-- `currentEpoch(issuer)`, at any gas. A call that ends with no error holds a whole argument that
is an address, returns the issuer's epoch in the state it starts from, and ends in a state that
reads as that state, with the logs it started with. -/
theorem currentEpoch_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = CURRENT_EPOCH_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    36 ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      stopped.output = word (epochOf state message.currentTarget (argument message.data 0)) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.currentEpoch_sound hfork hcode hvalue hprecompile hselector hrun herr

/--
info: 'AuthorizationRevocationRegistry.currentEpoch_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms currentEpoch_sound

/-- `status(issuer, id)`, at any gas. A call that ends with no error holds two whole arguments, the
first an address, returns whether the identifier is revoked for the issuer and the issuer's epoch
in the state it starts from (`statusOutput`), and ends in a state that reads as that state, with
the logs it started with. -/
theorem status_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = STATUS_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    68 ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      stopped.output = statusOutput state message.currentTarget (argument message.data 0)
        (argument message.data 1) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.status_sound hfork hcode hvalue hprecompile hselector hrun herr

/--
info: 'AuthorizationRevocationRegistry.status_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms status_sound

/-- `revoked(issuer, id)`, at any gas. A call that ends with no error holds two whole arguments,
the first an address, returns whether the identifier is revoked for the issuer in the state it
starts from, and ends in a state that reads as that state, with the logs it started with. -/
theorem revoked_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = REVOKED_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    68 ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      stopped.output = word (if isRevoked state message.currentTarget (argument message.data 0)
        (argument message.data 1) then 1 else 0) ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.revoked_sound hfork hcode hvalue hprecompile hselector hrun herr

/--
info: 'AuthorizationRevocationRegistry.revoked_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revoked_sound

/-- `REVOKE_TYPEHASH()`, at any gas. A call that ends with no error returns the EIP-712 type hash
of a revocation, and ends in a state that reads as the one it starts from, with the logs it
started with. -/
theorem revokeTypehash_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = REVOKE_TYPEHASH_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    stopped.output = word REVOKE_TYPEHASH ∧ ReadsAs stopped.state state ∧
      stopped.substate.logs = substate.logs :=
  Proofs.revokeTypehash_sound hfork hcode hvalue hprecompile hselector hrun herr

/--
info: 'AuthorizationRevocationRegistry.revokeTypehash_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revokeTypehash_sound

/-- `eip712Domain()`, at any gas. A call that ends with no error returns the fields of the EIP-712
domain (`domainOutput`), with the chain of the block and the account that runs the code, and ends
in a state that reads as the one it starts from, with the logs it started with. -/
theorem eip712Domain_sound (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = EIP712_DOMAIN_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    stopped.output =
        domainOutput message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs :=
  Proofs.eip712Domain_sound hfork hcode hvalue hprecompile hselector hrun herr

/--
info: 'AuthorizationRevocationRegistry.eip712Domain_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms eip712Domain_sound

/-! ## The functions that write -/

/-- `revoke(id)`, at any gas. A call that ends with no error holds a whole argument, returns
nothing, and revokes the identifier for the caller (`Revokes`): it sets the lowest byte of the
slot of that revocation to 1, keeps everything else of the state, and appends the log
`Revoked(caller, id)`. -/
theorem revoke_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = REVOKE_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    36 ≤ message.data.size ∧ stopped.output = .empty ∧
      Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
        message.caller.toU256.toNat (argument message.data 0) :=
  Proofs.revoke_sound hfork hcode hvalue hprecompile hselector hrun herr

/--
info: 'AuthorizationRevocationRegistry.revoke_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revoke_sound

/-- `revokeBySig(issuer, id, signature)`, at any gas. A call that ends with no error holds an
issuer that is an address and a signature that lies within the call data, returns nothing, was
authorized (`Authorized`): over the EIP-712 hash of the revocation, for the chain of the block and
the account that runs the code, the signature is the issuer's ECDSA signature when the issuer
holds no code, and the issuer's contract accepts it by ERC-1271 when it holds code; and revokes
the identifier for the issuer (`Revokes`). -/
theorem revokeBySig_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = REVOKE_BY_SIG_SELECTOR)
    (hdata : message.data.size < 2 ^ 32)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    argument message.data 0 < 2 ^ 160 ∧
      4 + argument message.data 2 + 32 + (bytesArgument message.data 2).size ≤
        message.data.size ∧
      stopped.output = .empty ∧
      Authorized message state (argument message.data 0) (argument message.data 1)
        (bytesArgument message.data 2) ∧
      Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
        (argument message.data 0) (argument message.data 1) :=
  Proofs.revokeBySig_sound hfork hcode hvalue hprecompile hselector hdata hrecover hrun herr

/--
info: 'AuthorizationRevocationRegistry.revokeBySig_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms revokeBySig_sound

/-- `advanceEpoch()`, at any gas. A call that ends with no error returns the caller's epoch plus
one, and advances the caller's epoch (`Advances`): the epoch was below `2 ^ 64 - 1`, the call adds
one to the word of its slot, keeps everything else of the state, and appends the log
`EpochAdvanced(caller, epoch)` with the epoch it reaches. -/
theorem advanceEpoch_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = ADVANCE_EPOCH_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    stopped.output =
        word (epochOf state message.currentTarget message.caller.toU256.toNat + 1) ∧
      Advances state stopped.state substate.logs stopped.substate.logs message.currentTarget
        message.caller.toU256.toNat :=
  Proofs.advanceEpoch_sound hfork hcode hvalue hprecompile hselector hrun herr

/--
info: 'AuthorizationRevocationRegistry.advanceEpoch_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms advanceEpoch_sound

end AuthorizationRevocationRegistry
