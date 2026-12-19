import AuthorizationRevocationRegistry.Proofs.Writes
import AuthorizationRevocationRegistry.Proofs.Authorize

/-!
# `revokeBySig` at the message boundary

A call that ends with no error decoded its arguments, was authorized for the issuer (`Authorized`,
`Assumptions.lean`), and its write was allowed: its effect is the one `Revokes` states
(`Spec.lean`). The canonical call with the ECDSA signature of an issuer that holds no code, in a
frame that may write and with `revokeBySigGas` (`Gas.lean`), ends with no error.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {stopped : Evm fork Nat}

/-- Every successful call of `revokeBySig` has the specified effects. -/
theorem Proofs.revokeBySig_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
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
        (argument message.data 0) (argument message.data 1) := by
  refine writeEntry (Q := fun stopped =>
      argument message.data 0 < 2 ^ 160 ∧
        4 + argument message.data 2 + 32 + (bytesArgument message.data 2).size ≤
          message.data.size ∧
        stopped.output = .empty ∧
        Authorized message state (argument message.data 0) (argument message.data 1)
          (bytesArgument message.data 2) ∧
        Revokes state stopped.state substate.logs stopped.substate.logs message.currentTarget
          (argument message.data 0) (argument message.data 1))
    hfork hcode hvalue hprecompile hselector hrun herr ?_
  intro g e hk
  refine authorize_safe hfork (meets_runs _ _) hdata hrecover ?_ hk
  intro g' size p x y z st ss rd after reads logs room hi len auth frame
  refine safe_of_store (extra := 3871 + storeGas fork)
    (revokeBySigBody hfork hi (beAt32_lt message.data 36) room (by omega))
    ?_ (fun _ _ h => h) frame
  rintro last ⟨stop, -, out, rev⟩
  exact ⟨stop, hi, len, out, auth, Revokes.afterReads reads logs rev⟩

/-- The canonical call of `revokeBySig` runs with the counted gas. -/
theorem Proofs.revokeBySig_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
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
        issuer id := by
  have hsig : signature.size < 2 ^ 31 := by rw [hauth.1]; decide
  obtain ⟨len, sel⟩ := signedSelector hdata hsig
  have enters : enterGas REVOKE_BY_SIG_SELECTOR = 163 := by decide
  unfold revokeBySigGas at hgas
  refine signedProcess hfork hcode hvalue hprecompile ?_
  refine HoareOn.seq (HoareOn.of_hoare
    (enter hfork hvalue len sel (by decide) (by rw [enters]; omega)).toG.toHoare) ?_
  refine HoareOn.seq (authorize_on hfork hdata hissuer hid hsig hrecover hnocode hread hauth
    hdepth (by rw [enters]; unfold AUTHORIZE_GAS; omega) (by omega)) (HoareOn.of_hoare ?_)
  rintro e ⟨g, size, p, x, y, z, st, ss, rd, bound, reads, logs, room, hk⟩
  rw [enters] at bound
  unfold AUTHORIZE_GAS at bound
  have can : CanStore message st :=
    ⟨hstatic, by rw [(reads.1 _ (by simp)).1]; exact haccount⟩
  obtain ⟨last, hr, bad | ⟨stop, err, out, rev⟩⟩ :=
    (revokeBySigBody (gas := g) hfork hissuer hid room (by omega)).toHoare e hk
  · exact False.elim (bad.2 can)
  · exact ⟨last, hr, stop, err, out, Revokes.afterReads reads logs rev⟩

end AuthorizationRevocationRegistry
