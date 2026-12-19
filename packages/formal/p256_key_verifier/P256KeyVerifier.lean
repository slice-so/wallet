import P256KeyVerifier.Code
import P256KeyVerifier.CodeHash
import P256KeyVerifier.Spec
import P256KeyVerifier.Assumptions
import P256KeyVerifier.Gas
import P256KeyVerifier.Proofs.Top

/-!
# `P256KeyVerifier`'s runtime bytecode, run by EthLib's interpreter

The end theorems, about a message call to `CODE` (`Code.lean`) as EthLib's `processMessage` runs
it, with gas counted as a natural number. The theorems hold at every fork from Fusaka, the first
with P256VERIFY at `0x100`; EthLib counts gas this way up to Glamsterdam, which adds a meter for
state gas.

- `verify_sound`: at any gas, a call that ends with no error returns the word of acceptance or of
  refusal, ends in a state that reads as the one it starts from, and accepts only what `accepts`
  (`Spec.lean`) accepts, with the P-256 decision that `p256Answers` defines (`Assumptions.lean`):
  P256VERIFY's or, when `CANARY` holds no code, also the fallback verifier's.
  `verify_sound_hypotheses` shows that its hypotheses hold together.
- `accepts_canary`: with code at `CANARY`, that decision is P256VERIFY's.
- `verify_decides_canary`: with code at `CANARY` and `verifyGas signature` gas (`Gas.lean`), the
  call ends with no error and returns the word of acceptance exactly when `accepts` holds with
  P256VERIFY's decision. `verify_decides_canary_hypotheses` shows that its hypotheses hold
  together.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

/-- Soundness at any gas. A call of `verify(key, hash, signature)`, ABI-encoded, with no value,
that ends with no error returns the word of acceptance or the word of refusal, ends in a state that
reads as the one it starts from (`ReadsAs`: the same account, storage and transient storage at
every address, and the same code at every code hash), and returns the word of acceptance only
when `accepts` holds, with `p256Answers` as the P-256 decision: P256VERIFY accepts the 160 bytes,
or `CANARY` holds no code and some message that the code's STATICCALL sends the fallback verifier
with those bytes ends with no error and returns a first word of 1. -/
theorem verify_sound {fork : Fork} (hfork : .fusaka ≤ fork)
    {message : Message fork} {state : TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    -- The message runs the code, with the call data of `verify(key, hash, signature)`.
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    -- It moves no value, and its code address is no precompile.
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    -- The hash is a word; the key is below `2 ^ 61` bytes and the signature below `2 ^ 31`.
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 31)
    -- The transaction runs SHA-256 at address 2 and P256VERIFY at `0x100`, which hold no code.
    (hsha : PrecompileReady message state (toAddressMasked 2))
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    -- Address 0 holds no code and runs no precompile.
    (hzero : ZeroReady message state)
    -- The fallback verifier holds code.
    (hfallback : HasCode state FALLBACK_VERIFIER)
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    (stopped.output = resultWord true ∨ stopped.output = resultWord false) ∧
      ReadsAs stopped.state state ∧
      (stopped.output = resultWord true → accepts (p256Answers message state) key hash signature) :=
  sound hfork hcode hdata hvalue hprecompile hhash hkey hsig hsha hp256 hzero hfallback hrun herr

/--
info: 'P256KeyVerifier.verify_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_sound

/-- The hypotheses of `verify_sound` hold together, for every key, hash and signature within its
bounds: `exampleMessage` with the call data of `verify(key, hash, signature)` and
`verifyGas signature` gas, in `exampleState`, which holds code at `CANARY` and at
`FALLBACK_VERIFIER` only, and the run that `verify_decides_canary` gives. -/
theorem verify_sound_hypotheses {fork : Fork} (hfork : .fusaka ≤ fork)
    {key signature : ByteArray} {hash : Nat}
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 31) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      PrecompileReady message state (toAddressMasked 2) ∧
      PrecompileReady message state (toAddressMasked 0x100) ∧ ZeroReady message state ∧
      HasCode state FALLBACK_VERIFIER ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none :=
  sound_hypotheses hfork hhash hkey hsig

/--
info: 'P256KeyVerifier.verify_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_sound_hypotheses

/-- With code at `CANARY`, the fallback verifier is not asked: `p256Answers` is P256VERIFY's
decision, and `verify_sound` says that the word of acceptance comes only with what `accepts`
accepts with that decision. -/
theorem accepts_canary {fork : Fork} {message : Message fork} {state : TransactionState}
    {key signature : ByteArray} {hash : Nat} (hcanary : HasCode state CANARY) :
    accepts (p256Answers message state) key hash signature ↔
      accepts precompileValid key hash signature := by
  have h : p256Answers message state = precompileValid := by
    funext input
    simp [p256Answers, hcanary]
  rw [h]

/--
info: 'P256KeyVerifier.accepts_canary' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms accepts_canary

/-- The decision with enough gas, on a chain that runs P256VERIFY. A call of
`verify(key, hash, signature)`, ABI-encoded, with no value, with code at `CANARY` and at the
fallback verifier, room for one more frame and `verifyGas signature` gas at least, ends with no
error, in a state that reads as the one it starts from, and returns the word of acceptance when
`accepts` holds with P256VERIFY's decision, and the word of refusal when it does not. -/
theorem verify_decides_canary {fork : Fork} (hfork : .fusaka ≤ fork)
    {message : Message fork} {state : TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    -- The message runs the code, with the call data of `verify(key, hash, signature)`.
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    -- It moves no value, and its code address is no precompile.
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    -- The hash is a word; the key is below `2 ^ 61` bytes and the signature below `2 ^ 31`.
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 31)
    -- The transaction runs SHA-256 at address 2 and P256VERIFY at `0x100`, which hold no code.
    (hsha : PrecompileReady message state (toAddressMasked 2))
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    -- The fallback verifier holds code.
    (hfallback : HasCode state FALLBACK_VERIFIER)
    -- `CANARY` holds code: the chain runs P256VERIFY.
    (hcanary : HasCode state CANARY)
    -- The calls are not too deep.
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    -- The message has `verifyGas signature` gas at least, and its gas is a word.
    (hgas : verifyGas signature ≤ message.gas) (hword : message.gas < 2 ^ 256) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ ReadsAs stopped.state state ∧
      (accepts precompileValid key hash signature → stopped.output = resultWord true) ∧
      (¬accepts precompileValid key hash signature → stopped.output = resultWord false) :=
  decides_canary hfork hcode hdata hvalue hprecompile hhash hkey hsig hsha hp256 hfallback hcanary
    hdepth hgas hword

/--
info: 'P256KeyVerifier.verify_decides_canary' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_decides_canary

/-- The hypotheses of `verify_decides_canary` hold together, for every key, hash and signature
within its bounds: `exampleMessage` with the call data of `verify(key, hash, signature)` and
`verifyGas signature` gas, in `exampleState`, which holds code at `CANARY` and at
`FALLBACK_VERIFIER` only. -/
theorem verify_decides_canary_hypotheses {fork : Fork} {key signature : ByteArray} {hash : Nat}
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 31) :
    ∃ (message : Message fork) (state : TransactionState),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      PrecompileReady message state (toAddressMasked 2) ∧
      PrecompileReady message state (toAddressMasked 0x100) ∧
      HasCode state FALLBACK_VERIFIER ∧ HasCode state CANARY ∧
      message.depth + 1 ≤ STACK_DEPTH_LIMIT ∧
      verifyGas signature ≤ message.gas ∧ message.gas < 2 ^ 256 :=
  decides_canary_hypotheses hhash hkey hsig

/--
info: 'P256KeyVerifier.verify_decides_canary_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms verify_decides_canary_hypotheses

end P256KeyVerifier
