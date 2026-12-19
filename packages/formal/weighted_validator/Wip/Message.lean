import WeightedValidator
import BytecodeLogic.Top

namespace WeightedValidator

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

def MessageResult {fork : Fork} (message : Message fork) (state : TransactionState)
    (hash : Nat) (signature : ByteArray) (stopped : Evm fork Nat) : Prop :=
  ReadsAs stopped.state state ∧
  (stopped.output = messageWord false ∨
    stopped.output = messageWord true ∧
      accepts (verifierAnswers message state) message.currentTarget.toU256.toNat hash
        (installed state message.currentTarget message.caller) signature)

theorem message_sound {fork : Fork} (hfork : .dencun ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {sender hash : Nat} {signature : ByteArray}
    (hcode : message.code = CODE) (hdata : message.data = messageCalldata sender hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hsender : sender < 2 ^ 160) (hhash : hash < 2 ^ 256) (hsig : signature.size < 2 ^ 61)
    (hrecover : PrecompileReady message state (toAddressMasked 1)) {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) : MessageResult message state hash signature stopped := by
  have hf : .shapella ≤ fork := Nat.le_trans (by decide : Fork.shapella ≤ .dencun) hfork
  by_cases hz : (installed state message.currentTarget message.caller).threshold = 0 ∨
      signature.size = 0
  · obtain ⟨reads, out⟩ := message_refusal hf hcode hdata hvalue hprecompile hsender hhash hsig
      hz hrun herr
    exact ⟨reads, .inl out⟩
  have hn : w (installed state message.currentTarget message.caller).threshold ≠ 0 := by
    intro he
    have ht : (installed state message.currentTarget message.caller).threshold < 2 ^ 256 :=
      Nat.lt_trans (Nat.mod_lt _ (Nat.two_pow_pos 24)) (by decide)
    have h := congrArg BitVec.toNat he
    rw [w_toNat ht] at h
    exact hz (.inl h)
  refine processMessage_of_safe (Q := MessageResult message state hash signature) hf hvalue hprecompile ?_ hrun herr
  obtain ⟨frame, steps, body | failed⟩ :=
    message_entry hf state substate hcode hdata hvalue hsender hhash hsig
  · refine Safe.of_reaches (steps.mono fun hs => .step hs) ?_
    refine Safe.of_any (bodyAny hf hhash) ?_ body
    rintro e ⟨s, t, reads, hk⟩
    refine Safe.of_any (enterParseAny hf _ _ _ _ _ hn) ?_ hk
    intro parse start
    refine Safe.of_any (approvalEnds hf hdata hsig (fun h => hz (.inr h)) _ _) ?_ start
    rintro after (refusal | ⟨xs, ends, offsets, parsed, positive, room, ready⟩)
    · refine Safe.of_any (message_return (p := 416) (by decide) (by decide) false
        _ _ _ _ _ _ _) ?_ refusal
      rintro last ⟨stop, -, out, eq, -⟩
      exact Safe.of_stopped stop fun _ => ⟨eq.symm ▸ reads, .inl out⟩
    -- At 0x29e4 carry Checked through _verifySorted. Relate runtimeDigest to digest
    -- and use message_return at 0x223b.
    sorry
  · exact Safe.of_reaches (steps.mono fun hs => .step hs) (Safe.of_failed failed)

end WeightedValidator
