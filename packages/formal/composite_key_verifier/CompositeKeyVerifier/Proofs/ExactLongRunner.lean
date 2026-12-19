import CompositeKeyVerifier.Settles
import CompositeKeyVerifier.Proofs.RecoverExact
import BytecodeLogic.Precompile
import CompositeKeyVerifier.Proofs.VerifierCall

/-!
# The messages to verifiers, on which the runner of `processMessage` never fails

`ToVerifier`: a message that the code's STATICCALL sends to a verifier, with call data on which it
settles (`VerifierSettles`), from a frame whose state reads as `start`, with the gas that the
verifier needs. `processRunner` never fails on such a message (`not_failsOn_verifier`), nor on one
of `ToMember`, the messages of either kind of member (`not_failsOn_member`). `RunsBoth` is the
assumption on the frames that end messages under which the checks of both kinds of member hold;
`processRunner` meets it (`meetsOk_runsBoth`), and `HoareOn.assumption` and `HoareOn.mono` carry
a triple of one kind of member to `RunsBoth` and `ToMember` (`on_member_of_precompile`,
`on_member_of_verifier`).
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-- A message that the code's STATICCALL sends to a verifier, with call data on which the verifier
settles with `need` gas, from a frame whose state reads as `start`, with `need` gas at least. -/
def ToVerifier (top : Message fork) (start : TransactionState) (need : Nat)
    (caller : Evm fork Nat) (msg : Message fork) : Prop :=
  ∃ verifier data, VerifierSettles top start verifier data need ∧
    VerifierMessage top caller.state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg ∧
    ReadsAs caller.state start ∧ need ≤ msg.gas

/-- The messages of the check of either kind of member: to ECRECOVER, or to a verifier that
settles. -/
def ToMember (top : Message fork) (start : TransactionState) (need : Nat)
    (caller : Evm fork Nat) (msg : Message fork) : Prop :=
  ToPrecompile caller msg ∨ ToVerifier top start need caller msg

/-- A message that the code sends to a verifier has a target. -/
theorem target_of_verifierMessage {top msg : Message fork} {state : TransactionState}
    {verifier : Address} {data : ByteArray} (h : VerifierMessage top state verifier data msg) :
    msg.target = some verifier := by
  obtain ⟨_, _, _, _, hm⟩ := h
  rw [hm]

/-- The runner of `processMessage` never fails on a message to a verifier, with call data on which
it settles: the message ends in the frame that `VerifierSettles` gives. -/
theorem not_failsOn_verifier {top : Message fork} {start : TransactionState} {need bound : Nat}
    {evm : Evm fork Nat} :
    ¬FailsOn (ToVerifier top start need) bound (processRunner fork bound) evm := by
  rintro ⟨-, caller, msg, resume, -, ⟨v, data, hs, hm, hr, hn⟩, lt, e, he⟩
  obtain ⟨child, hrun, -⟩ := hs.2 msg caller.state caller.substate.child hm hr hn
  simp only [processRunner, target_of_verifierMessage hm] at he
  rw [he] at hrun
  cases hrun

/-- The runner of `processMessage` never fails on a message of either kind of member. -/
theorem not_failsOn_member {top : Message fork} {start : TransactionState} {need bound : Nat}
    {evm : Evm fork Nat} :
    ¬FailsOn (ToMember top start need) bound (processRunner fork bound) evm := by
  rintro ⟨running, caller, msg, resume, sent, hS | hS, rest⟩
  · exact not_failsOn_processRunner ⟨running, caller, msg, resume, sent, hS, rest⟩
  · exact not_failsOn_verifier ⟨running, caller, msg, resume, sent, hS, rest⟩

/-- The frame that ends a message meets the assumptions of both kinds of member: it is where a
precompile stops, for a message to a precompile, and the frame of `processMessage`. -/
def RunsBoth (caller : Evm fork Nat) (msg : Message fork) (child : Evm fork Nat) : Prop :=
  RunsPrecompile caller msg child ∧ Runs caller msg child

/-- The runner of `processMessage` gives only frames of `RunsBoth`. -/
theorem meetsOk_runsBoth (bound : Nat) :
    MeetsOk (RunsBoth (fork := fork)) (processRunner fork (Meter := Nat) bound) :=
  fun caller msg lt child ran =>
    ⟨(meets_runsPrecompile bound).ok caller msg lt child ran,
      (meets_runs fork bound).ok caller msg lt child ran⟩

/-- A triple of the check of a 20-byte member, under `RunsBoth` and `ToMember`. -/
theorem on_member_of_precompile {top : Message fork} {start : TransactionState} {need : Nat}
    {P Q : Evm fork Nat → Prop} (h : HoareOn fork RunsPrecompile ToPrecompile P Q) :
    HoareOn fork RunsBoth (ToMember top start need) P Q :=
  (h.assumption fun _ _ _ hb => hb.1).mono fun _ _ hs => .inl hs

/-- A triple of the check of a longer member, under `RunsBoth` and `ToMember`. -/
theorem on_member_of_verifier {top : Message fork} {start : TransactionState} {need : Nat}
    {P Q : Evm fork Nat → Prop} (h : HoareOn fork Runs (ToVerifier top start need) P Q) :
    HoareOn fork RunsBoth (ToMember top start need) P Q :=
  (h.assumption fun _ _ _ hb => hb.2).mono fun _ _ hs => .inr hs

end CompositeKeyVerifier.Exact
