import CompositeKeyVerifier.Code
import CompositeKeyVerifier.CodeHash
import CompositeKeyVerifier.Spec
import CompositeKeyVerifier.AddressKeys
import CompositeKeyVerifier.Proofs.Refusal
import CompositeKeyVerifier.Proofs.Empty
import CompositeKeyVerifier.Proofs.Member
import BytecodeLogic.Safe
import CompositeKeyVerifier.Proofs.Answers
import CompositeKeyVerifier.Proofs.Sound
import CompositeKeyVerifier.Proofs.ExactTop
import CompositeKeyVerifier.Proofs.ExactAllTop
import CompositeKeyVerifier.Proofs.ExactAllSettles
import CompositeKeyVerifier.Proofs.Example

/-!
# `CompositeKeyVerifier`'s runtime bytecode, run by EthLib's interpreter

The end theorems, about a message call to `CODE` (`Code.lean`) as EthLib's `processMessage` runs
it, with gas counted as a natural number. The theorems hold at every fork from Shapella, the first
with PUSH0; EthLib counts gas this way up to Glamsterdam, which adds a meter for state gas.

- `verify_refuses_malformed_header`, `verify_refuses_empty_key`, `verify_refuses_empty_signature`:
  calls that return the word of refusal, with enough gas.
- `verify_sound`: at any gas, a call that ends with no error returns the word of acceptance or of
  refusal, ends in a state that reads as the one it starts from, and accepts only what `accepts`
  accepts, with the answers of the verifiers as `verifierAnswers` defines them
  (`Assumptions.lean`).
  `verify_sound_hypotheses` shows that its hypotheses hold together, and `accepts_addresses` that
  for a key whose members are all addresses `accepts` asks no verifier.
- `verify_decides_addresses`: for a key whose members are all addresses (`AddressKey`), with
  `verifyGas key` gas (`AddressKeys.lean`), the call ends with no error and returns the word of
  acceptance exactly when `accepts` holds. `verify_decides_addresses_hypotheses` shows that its
  hypotheses hold together.
- `verify_decides`: for every call whose verifiers settle with `need` gas on the call data that it
  can send them (`VerifiersSettle`, `Settles.lean`), with `verifyGasWith need key signature` gas,
  the call ends with no error and returns the word of acceptance exactly when `accepts` holds, with
  the answers of the verifiers as `verifierAnswers` defines them. `verify_decides_hypotheses` shows
  that its hypotheses hold together for a key with a member longer than 20 bytes and a signature
  with an entry for it.
- `verify_accepts_example`: a call that returns the word of acceptance, by `verify_decides`, with a
  key whose one member names a verifier that returns the word of acceptance for every call
  (`Proofs/Example.lean`).
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork byteAtOrZero toAddressMasked)
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

/-- A call of `verify(key, hash, signature)`, ABI-encoded, whose key has a malformed header
(fewer than two bytes, a threshold of `0`, or a threshold above the count) returns the word of
refusal (`0xffffffff` in the high four bytes) without an error, and changes neither the state nor
the substate. `accepts` refuses that key for every account and every answer of the verifiers. -/
theorem verify_refuses_malformed_header {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : State.TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    -- The message runs the code, with the call data of `verify(key, hash, signature)`.
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    -- It moves no value, and its code address is no precompile.
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    -- The hash is a word; the key and the signature are below `2 ^ 61` bytes.
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    -- The message has 1700 gas at least.
    (hgas : 1700 ≤ message.gas)
    -- The header of the key is malformed.
    (hbad : ¬(2 ≤ key.size ∧ 1 ≤ (byteAtOrZero key 0).toNat ∧
      (byteAtOrZero key 0).toNat ≤ (byteAtOrZero key 1).toNat)) :
    (∀ answers self, ¬accepts answers self key hash signature) ∧
    ∃ stopped : Evm fork Nat, stopped.error = none ∧ stopped.output = resultWord false ∧
      stopped.state = state ∧ stopped.substate = substate ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped := by
  refine ⟨fun _ _ h => hbad (headerValid_of_accepts h), ?_⟩
  have hstart : startState fork message state = state := by
    have : ¬fork < .paris := fun h => absurd (Nat.lt_of_le_of_lt hfork h) (by decide)
    simp [startState, this]
  obtain ⟨stopped, ⟨-, herr, hout, hst, hsub⟩, hrun⟩ := processMessage_of_spec
    (refuses (message := message) (state := state) (substate := substate) hfork hvalue hdata hhash hkey hsig hbad hgas)
    (by rw [hvalue]; simp) hprecompile
    (known_of_at_empty (by rw [hstart]; exact at_startFrame hcode state substate))
  refine ⟨stopped, herr, hout, hst, hsub, ?_⟩
  rw [hrun, rollbackOnError_of_error_eq_none herr]

/--
info: 'CompositeKeyVerifier.verify_refuses_malformed_header' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_refuses_malformed_header

/-- The hypotheses on the key hold of some key: a call with the empty key returns the word of
refusal, from any hash, any signature below `2 ^ 61` bytes and 1700 gas. -/
theorem verify_refuses_empty_key {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : State.TransactionState} {substate : Substate}
    {signature : ByteArray} {hash : Nat}
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata .empty hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hsig : signature.size < 2 ^ 61) (hgas : 1700 ≤ message.gas) :
    ∃ stopped : Evm fork Nat, stopped.error = none ∧ stopped.output = resultWord false ∧
      stopped.state = state ∧ stopped.substate = substate ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped :=
  (verify_refuses_malformed_header hfork hcode hdata hvalue hprecompile hhash (by decide) hsig hgas
    (by decide)).2

/--
info: 'CompositeKeyVerifier.verify_refuses_empty_key' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_refuses_empty_key

/-- A call of `verify(key, hash, signature)` with the empty signature returns the word of refusal
without an error, and changes neither the state nor the substate, for every key. `accepts`
refuses the empty signature for every account and every answer of the verifiers. With a valid
header, the code computes the digest and reads every member before it refuses, and sends no
message. -/
theorem verify_refuses_empty_signature {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : State.TransactionState} {substate : Substate}
    {key : ByteArray} {hash : Nat}
    -- The message runs the code, with the call data of `verify(key, hash, "")`.
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash .empty)
    -- It moves no value, and its code address is no precompile.
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    -- The hash is a word; the key is below `2 ^ 61` bytes.
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61)
    -- The message has 400000 gas at least.
    (hgas : 400000 ≤ message.gas) :
    (∀ answers self, ¬accepts answers self key hash .empty) ∧
    ∃ stopped : Evm fork Nat, stopped.error = none ∧ stopped.output = resultWord false ∧
      stopped.state = state ∧ stopped.substate = substate ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped := by
  refine ⟨fun _ _ => not_accepts_empty, ?_⟩
  by_cases hgood : HeaderValid key
  · have hstart : startState fork message state = state := by
      have : ¬fork < .paris := fun h => absurd (Nat.lt_of_le_of_lt hfork h) (by decide)
      simp [startState, this]
    obtain ⟨stopped, ⟨-, herr, hout, hst, hsub⟩, hrun⟩ := processMessage_of_spec
      (empty_refused (message := message) (state := state) (substate := substate) hfork hvalue
        hdata hhash hkey hgood hgas)
      (by rw [hvalue]; simp) hprecompile
      (known_of_at_empty (by rw [hstart]; exact at_startFrame hcode state substate))
    refine ⟨stopped, herr, hout, hst, hsub, ?_⟩
    rw [hrun, rollbackOnError_of_error_eq_none herr]
  · exact (verify_refuses_malformed_header hfork hcode hdata hvalue hprecompile hhash hkey
      (by decide) (by omega) hgood).2

/--
info: 'CompositeKeyVerifier.verify_refuses_empty_signature' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_refuses_empty_signature

/-- Soundness at any gas. A call of `verify(key, hash, signature)`, ABI-encoded, with no value,
that ends with no error returns the word of acceptance or the word of refusal, ends in a state that
reads as the one it starts from (`ReadsAs`: the same account, storage and transient storage at
every address, and the same code at every code hash), and returns the word of acceptance only
when `accepts` holds, with `verifierAnswers` as what each verifier answers: whether some message
that the code's STATICCALL sends it ends with no error and returns the word of acceptance. -/
theorem verify_sound {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : State.TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    -- The message runs the code, with the call data of `verify(key, hash, signature)`.
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    -- It moves no value, and its code address is no precompile.
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    -- The hash is a word; the key and the signature are below `2 ^ 61` bytes.
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    -- The transaction runs ECRECOVER at address 1, which holds no code.
    (hrecover : RecoverReady message state)
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    (stopped.output = resultWord true ∨ stopped.output = resultWord false) ∧
      ReadsAs stopped.state state ∧
      (stopped.output = resultWord true →
        accepts (verifierAnswers message state) message.currentTarget.toU256.toNat key hash
          signature) :=
  sound hfork hcode hdata hvalue hprecompile hhash hkey hsig hrecover hrun herr

/--
info: 'CompositeKeyVerifier.verify_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_sound

/-- For a key whose members, as `parseMembers` reads them, are all 20-byte addresses, `accepts`
does not depend on what the verifiers answer: with such a key, `verify_sound` says that the word of
acceptance comes only with signatures that ECDSA recovery takes to enough members. -/
theorem accepts_addresses {answers answers' : Nat → ByteArray → Bool} {self : Nat}
    {key signature : ByteArray} {hash : Nat}
    (haddresses : ∀ members, parseMembers key (byteAtOrZero key 1).toNat 2 = some members →
      ∀ member ∈ members, member.size = 20) :
    accepts answers self key hash signature ↔ accepts answers' self key hash signature := by
  have h : ∀ a b : Nat → ByteArray → Bool, accepts a self key hash signature →
      accepts b self key hash signature := by
    rintro a b ⟨h2, h1, ht, members, entries, hm, he, hl, hasc, hall⟩
    refine ⟨h2, h1, ht, members, entries, hm, he, hl, hasc, fun entry hentry => ?_⟩
    obtain ⟨hlt, hs⟩ := hall entry hentry
    refine ⟨hlt, ?_⟩
    have h20 := haddresses members hm _ (List.getElem_mem hlt)
    simpa [signs, h20] using hs
  exact ⟨h _ _, h _ _⟩

/--
info: 'CompositeKeyVerifier.accepts_addresses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms accepts_addresses

/-- A message to `CODE` with the call data `data`, `gas` gas and no code address, in a block and a
transaction whose fields are all zero but the chain identifier, with the precompiles at their own
addresses. -/
def exampleMessage (fork : Fork) (data : ByteArray) (gas : Nat) : Message fork where
  blockEnv :=
    { chainId := 1
      coinbase := 0
      number := 0
      gasLimit := 0
      timestamp := 0
      difficulty := 0
      blockHashes := []
      baseFeePerGas := fun _ => 0
      prevRandao := fun _ => 0
      excessBlobGas := fun _ => 0
      parentBeaconBlockRoot := fun _ => 0
      slotNumber := fun _ => 0 }
  txEnv :=
    { origin := 0
      gasPrice := 0
      blobVersionedHashes := fun _ => [] }
  caller := 0
  target := some 0
  currentTarget := 0
  gas := gas
  value := 0
  data := data
  codeAddress := none
  code := CODE
  depth := 0
  shouldTransferValue := true
  isStatic := false
  disablePrecompiles := false

/-- The state with no account, no storage and no code. -/
def exampleState : TransactionState :=
  TransactionState.ofBlock ⟨⟨∅, ∅, ∅⟩, ∅, ∅, ∅, ∅⟩

/-- The account at address 1 of `exampleState` holds no code. -/
theorem exampleState_recover :
    (exampleState.getAccount (EthLib.Base.toAddressMasked 1)).codeHash =
      EthLib.Execution.State.EMPTY_CODE_HASH := by
  simp [exampleState, TransactionState.ofBlock, TransactionState.getAccount,
    TransactionState.getAccountOptional, State.State.getAccountOptional,
    EthLib.Execution.State.EMPTY_ACCOUNT]

/-- The hypotheses of `verify_sound` hold together: `exampleMessage` with the call data of
`verify("", 0, "")` and 1700 gas, from `exampleState`, ends with no error. -/
theorem verify_sound_hypotheses {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (key signature : ByteArray) (hash : Nat) (stopped : Evm fork Nat),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      hash < 2 ^ 256 ∧ key.size < 2 ^ 61 ∧ signature.size < 2 ^ 61 ∧
      RecoverReady message state ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none := by
  obtain ⟨stopped, herr, -, -, -, hrun⟩ := verify_refuses_malformed_header hfork
    (message := exampleMessage fork (verifyCalldata .empty 0 .empty) 1700) (state := exampleState)
    (substate := Substate.empty) (key := .empty) (signature := .empty) (hash := 0) rfl rfl rfl rfl
    (Nat.two_pow_pos _) (Nat.two_pow_pos _) (Nat.two_pow_pos _) (Nat.le_refl _) (by decide) |>.2
  exact ⟨exampleMessage fork (verifyCalldata .empty 0 .empty) 1700, exampleState, Substate.empty,
    .empty, .empty, 0, stopped, rfl, rfl, rfl, rfl, Nat.two_pow_pos _, Nat.two_pow_pos _,
    Nat.two_pow_pos _, ⟨rfl, exampleState_recover⟩, hrun, herr⟩

/--
info: 'CompositeKeyVerifier.verify_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_sound_hypotheses

/-- Completeness for keys of addresses. A call of `verify(key, hash, signature)`, ABI-encoded, with
no value, whose key's members are all 20-byte addresses (`AddressKey`), with `verifyGas key` gas at
least and room for one more frame, ends with no error, in a state that reads as the one it starts
from, and returns the word of acceptance when `accepts` holds and the word of refusal when it does
not. Such a key asks no verifier, so the statement holds for every `answers`. -/
theorem verify_decides_addresses {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : State.TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    -- The message runs the code, with the call data of `verify(key, hash, signature)`.
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    -- It moves no value, and its code address is no precompile.
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    -- The hash is a word; the key and the signature are below `2 ^ 61` bytes.
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    -- The transaction runs ECRECOVER at address 1, which holds no code.
    (hrecover : RecoverReady message state)
    -- Every member of the key is an address.
    (haddresses : AddressKey key)
    -- The call to ECRECOVER is not too deep.
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    -- The message has `verifyGas key` gas at least, and its gas is a word.
    (hgas : verifyGas key ≤ message.gas) (hword : message.gas < 2 ^ 256)
    (answers : Nat → ByteArray → Bool) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ ReadsAs stopped.state state ∧
      (accepts answers message.currentTarget.toU256.toNat key hash signature →
        stopped.output = resultWord true) ∧
      (¬accepts answers message.currentTarget.toU256.toNat key hash signature →
        stopped.output = resultWord false) :=
  Exact.verify_decides_addresses hfork hcode hdata hvalue hprecompile hhash hkey hsig hrecover.1
    hrecover.2 haddresses hdepth hgas hword answers

/--
info: 'CompositeKeyVerifier.verify_decides_addresses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_decides_addresses

/-- A key of one member, the address 1, with a threshold of 1. -/
def exampleKey : ByteArray :=
  ⟨#[1, 1, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]⟩

/-- The hypotheses of `verify_decides_addresses` hold together: `exampleMessage` with the call data
of `verify(exampleKey, 0, "")` and `verifyGas exampleKey` gas, from `exampleState`. -/
theorem verify_decides_addresses_hypotheses {fork : Fork} :
    ∃ (message : Message fork) (state : TransactionState) (key signature : ByteArray) (hash : Nat),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      hash < 2 ^ 256 ∧ key.size < 2 ^ 61 ∧ signature.size < 2 ^ 61 ∧
      RecoverReady message state ∧ AddressKey key ∧
      message.depth + 1 ≤ STACK_DEPTH_LIMIT ∧
      verifyGas key ≤ message.gas ∧ message.gas < 2 ^ 256 := by
  refine ⟨exampleMessage fork (verifyCalldata exampleKey 0 .empty) (verifyGas exampleKey),
    exampleState, exampleKey, .empty, 0, rfl, rfl, rfl, rfl, Nat.two_pow_pos _, by decide,
    Nat.two_pow_pos _, ⟨rfl, exampleState_recover⟩, ?_, ?_, Nat.le_refl _, ?_⟩
  rotate_left
  · show 0 + 1 ≤ STACK_DEPTH_LIMIT
    decide
  · show verifyGas exampleKey < 2 ^ 256
    decide
  intro i hi
  have hcount : (byteAtOrZero exampleKey 1).toNat = 1 := by decide
  have h0 : i = 0 := by omega
  subst h0
  decide

/--
info: 'CompositeKeyVerifier.verify_decides_addresses_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_decides_addresses_hypotheses

/-- Completeness. A call of `verify(key, hash, signature)`, ABI-encoded, with no value, whose
verifiers settle with `need` gas on the call data that the call can send them (`VerifiersSettle`:
for each member longer than 20 bytes and each entry of the signature for it, the verifier that the
member names holds code, and each message that the code's STATICCALL sends it with the call data of
`verify` with the rest of the member, the digest and the entry's signature, and with `need` gas at
least, ends in a frame that, with no error, has used at most `need` gas, and that answers what
`Accepting` says), with `verifyGasWith need key signature` gas at least and room for one more
frame, ends with no error, in a state that reads as the one it starts from, and returns the word
of acceptance when `accepts` holds and the word of refusal when it does not, with
`verifierAnswers` as what each verifier answers. -/
theorem verify_decides {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : State.TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat} {need : Nat}
    -- The message runs the code, with the call data of `verify(key, hash, signature)`.
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    -- It moves no value, and its code address is no precompile.
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    -- The hash is a word; the key and the signature are below `2 ^ 61` bytes.
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    -- The transaction runs ECRECOVER at address 1, which holds no code.
    (hrecover : RecoverReady message state)
    -- Each verifier settles with `need` gas on each call data that the call can send it.
    (hsettle : VerifiersSettle message state key hash signature need)
    -- The calls to ECRECOVER and to the verifiers are not too deep.
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    -- The message has `verifyGasWith need key signature` gas at least, and its gas is a word.
    (hgas : verifyGasWith need key signature ≤ message.gas) (hword : message.gas < 2 ^ 256) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ ReadsAs stopped.state state ∧
      (accepts (verifierAnswers message state) message.currentTarget.toU256.toNat key hash
          signature → stopped.output = resultWord true) ∧
      (¬accepts (verifierAnswers message state) message.currentTarget.toU256.toNat key hash
          signature → stopped.output = resultWord false) :=
  Exact.verify_decides hfork hcode hdata hvalue hprecompile hhash hkey hsig hrecover.1 hrecover.2
    hsettle hdepth hgas hword

/--
info: 'CompositeKeyVerifier.verify_decides' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_decides

/-- `exampleMessage`, in a transaction that maps only address 1 to a precompile, ECRECOVER. -/
def exampleRecoverMessage (fork : Fork) (data : ByteArray) (gas : Nat) : Message fork :=
  { exampleMessage fork data gas with
    txEnv := { (exampleMessage fork data gas).txEnv with
      precompiles := fun address => if address = toAddressMasked 1 then some address else none } }

/-- No account of `exampleState` holds code. -/
theorem exampleState_no_code (address : EthLib.Base.Address) :
    (exampleState.getAccount address).codeHash = EthLib.Execution.State.EMPTY_CODE_HASH := by
  simp [exampleState, TransactionState.ofBlock, TransactionState.getAccount,
    TransactionState.getAccountOptional, State.State.getAccountOptional,
    EthLib.Execution.State.EMPTY_ACCOUNT]

/-- The hypotheses of `verify_decides` hold together for a key with a member longer than 20 bytes
and a signature with an entry for it, so that `VerifiersSettle` asks something of the member's
verifier: `exampleRecoverMessage` with the call data of
`verify(exampleVerifierKey, 0, exampleEntrySignature)` and
`verifyGasWith 100000 exampleVerifierKey exampleEntrySignature` gas, from `exampleState`, where the
verifier at address `0x1000` holds no code and so settles on any call data with 100,000 gas. -/
theorem verify_decides_hypotheses {fork : Fork} :
    ∃ (message : Message fork) (state : TransactionState) (key signature : ByteArray)
      (hash need : Nat),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      hash < 2 ^ 256 ∧ key.size < 2 ^ 61 ∧ signature.size < 2 ^ 61 ∧
      RecoverReady message state ∧ VerifiersSettle message state key hash signature need ∧
      message.depth + 1 ≤ STACK_DEPTH_LIMIT ∧
      verifyGasWith need key signature ≤ message.gas ∧ message.gas < 2 ^ 256 ∧
      20 < beAt key 2 2 ∧ (byteAtOrZero signature 0).toNat = 0 ∧
      0 + 3 + beAt signature 1 2 ≤ signature.size := by
  refine ⟨exampleRecoverMessage fork (verifyCalldata exampleVerifierKey 0 exampleEntrySignature)
      (verifyGasWith 100000 exampleVerifierKey exampleEntrySignature), exampleState,
    exampleVerifierKey, exampleEntrySignature, 0, 100000, rfl, rfl, rfl, rfl, Nat.two_pow_pos _,
    by decide, by decide, ⟨by simp [exampleRecoverMessage], exampleState_no_code _⟩, ?_, ?_,
    Nat.le_refl _, ?_, by decide, by decide, by decide⟩
  rotate_left
  · show 0 + 1 ≤ STACK_DEPTH_LIMIT
    decide
  · show verifyGasWith 100000 exampleVerifierKey exampleEntrySignature < 2 ^ 256
    decide
  intro i hi _ a _ _
  have hcount : (byteAtOrZero exampleVerifierKey 1).toNat = 1 := by decide
  have h0 : i = 0 := by omega
  subst h0
  have hv : beAt (keyMember exampleVerifierKey 0) 0 20 = 0x1000 := by decide
  rw [hv]
  refine verifierSettles_no_code 100000 (exampleState_no_code _) ?_ _
  simp only [exampleRecoverMessage, ite_eq_right_iff, reduceCtorEq, imp_false]
  decide

/--
info: 'CompositeKeyVerifier.verify_decides_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_decides_hypotheses

/-- Some call of `verify` returns the word of acceptance: `exampleRecoverMessage` with the call
data of `verify(exampleVerifierKey, 0, exampleEntrySignature)` and
`verifyGasWith 16 exampleVerifierKey exampleEntrySignature` gas, from `acceptState`, whose account
at `0x1000` holds `ACCEPT_CODE` (`Proofs/Example.lean`), a verifier that returns the word of
acceptance for every call. The key's one member names that verifier, with a threshold of 1, and
the signature's one entry is for that member. `accepts` holds, with `verifierAnswers`, and the
call ends by `verify_decides`. -/
theorem verify_accepts_example {fork : Fork} (hfork : .shapella ≤ fork) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (key signature : ByteArray) (hash : Nat) (stopped : Evm fork Nat),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      accepts (verifierAnswers message state) message.currentTarget.toU256.toNat key hash
        signature ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = resultWord true := by
  let message := exampleRecoverMessage fork
    (verifyCalldata exampleVerifierKey 0 exampleEntrySignature)
    (verifyGasWith 16 exampleVerifierKey exampleEntrySignature)
  have hpre : message.txEnv.precompiles ACCEPT_ADDRESS = none := by
    simp only [message, exampleRecoverMessage, ite_eq_right_iff, reduceCtorEq, imp_false]
    decide
  have hacc := accepts_accept hfork hpre 0
  obtain ⟨stopped, hrun, herr, -, hyes, -⟩ := verify_decides hfork (message := message)
    (state := acceptState) (substate := .empty) rfl rfl rfl rfl (Nat.two_pow_pos _) (by decide)
    (by decide) ⟨by simp [message, exampleRecoverMessage], acceptState_recover⟩
    (verifiersSettle_accept hfork (Nat.le_refl _) hpre)
    (by show 0 + 1 ≤ STACK_DEPTH_LIMIT; decide) (Nat.le_refl _)
    (by show verifyGasWith 16 exampleVerifierKey exampleEntrySignature < 2 ^ 256; decide)
  exact ⟨message, acceptState, .empty, _, _, 0, stopped, rfl, rfl, hacc, hrun, herr, hyes hacc⟩

/--
info: 'CompositeKeyVerifier.verify_accepts_example' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_accepts_example

end CompositeKeyVerifier
