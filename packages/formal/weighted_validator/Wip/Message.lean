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
  refine processMessage_of_safe hf hvalue hprecompile ?_ hrun herr
  obtain ⟨frame, steps, body | failed⟩ :=
    message_entry hf state substate hcode hdata hvalue hsender hhash hsig
  · refine Safe.of_reaches (steps.mono fun hs => .step hs) ?_
    -- From 0x21a9, establish the caller's storage reads and the digest, then the parse
    -- and Checked invariant through _verifySorted. Both exits need the ABI return at 0x435.
    sorry
  · exact Safe.of_reaches (steps.mono fun hs => .step hs) (Safe.of_failed failed)

end WeightedValidator
