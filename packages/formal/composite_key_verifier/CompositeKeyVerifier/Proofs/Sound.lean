import CompositeKeyVerifier.Proofs.TopLoop
import CompositeKeyVerifier.Proofs.LongCheck
import CompositeKeyVerifier.Proofs.Answers

/-!
# Soundness at any gas, from the checks of the members

`sound`: the two checks of members (`Recover.address_check`, `long_check`) under the runner of
`processMessage`, with `signs` and the answers of `verifierAnswers` as the check, over the states
that read as the state the call starts from, joined by `verify_ends` and `verify_accepts`.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-- A call of `verify(key, hash, signature)` that ends with no error returns the word of
acceptance or of refusal, ends in a state that reads as the one it starts from, and returns the
word of acceptance only for what `accepts` accepts, with `verifierAnswers` as the answers. -/
theorem sound (hfork : .shapella ≤ fork) {message : Message fork} {state : TransactionState}
    {substate : Substate} {key signature : ByteArray} {hash : Nat}
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    (hrecover : RecoverReady message state)
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    (stopped.output = resultWord true ∨ stopped.output = resultWord false) ∧
      ReadsAs stopped.state state ∧
      (stopped.output = resultWord true →
        accepts (verifierAnswers message state) message.currentTarget.toU256.toNat key hash
          signature) := by
  have hcode1 : ∀ (st : TransactionState) (sub : Substate), ReadsAs st state →
      (st.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH := fun st _ h => by
    rw [getAccount_of_sameOutside h.1]; exact hrecover.2
  have haddr := Recover.address_check (runChild := processRunner fork message.gas) hfork
    (meets_runsPrecompile message.gas) hdata hrecover.1 hcode1
    (fun _ _ _ _ h h' => h'.trans h) (verifierAnswers message state)
    (t := (EthLib.Base.byteAtOrZero key 0).toNat) (c := (EthLib.Base.byteAtOrZero key 1).toNat)
    (dg := digest message.currentTarget.toU256.toNat hash)
  have hlong := long_check (runChild := processRunner fork message.gas) hfork
    (meets_runs fork message.gas) hdata state
    (t := (EthLib.Base.byteAtOrZero key 0).toNat) (c := (EthLib.Base.byteAtOrZero key 1).toNat)
    (dg := digest message.currentTarget.toU256.toNat hash)
  obtain ⟨hreads, hout⟩ := verify_ends hfork hcode hdata hvalue hprecompile hhash hkey hsig
    (ReadsAs.refl state) haddr hlong hrun herr
  refine ⟨hout.elim .inr fun h => .inl h.1, hreads, fun htrue => ?_⟩
  exact verify_accepts hfork hcode hdata hvalue hprecompile hhash hkey hsig (ReadsAs.refl state)
    haddr hlong (fun _ _ h => h) hrun herr htrue

end CompositeKeyVerifier
