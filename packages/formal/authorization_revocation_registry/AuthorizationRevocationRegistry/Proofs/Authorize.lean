import AuthorizationRevocationRegistry.Proofs.IssuerContract
import AuthorizationRevocationRegistry.Proofs.IssuerEoa
import AuthorizationRevocationRegistry.Proofs.SigDecodeCanonical

/-! # Authorization of a revocation by signature -/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate}

open GasCosts

/-- The decoder, digest, probe, cold code read, fields, input, call and comparison.
The comparison budget also covers the gas withheld when forwarding to ECRECOVER. -/
def AUTHORIZE_GAS : Nat := 348 + 634 + 12 + 3100 + 171 + 178 + 6002 + 157

private theorem issuerGasLeft {g cold fields gas : Nat} (hc : cold ≤ 3100) (hf : fields ≤ 171)
    (hl : g - 348 - 634 - 12 - cold - fields - 178 - 6002 ≤ gas) :
    g - 10602 ≤ gas - 157 := by
  rw [show 10602 = 10445 + 157 by rfl, ← Nat.sub_sub]
  apply Nat.sub_le_sub_right
  refine Nat.le_trans ?_ hl
  simp only [Nat.sub_sub]
  apply Nat.sub_le_sub_left
  omega

/-- With enough gas, for the canonical call data and the ECDSA signature of an issuer that holds
no code: the run reaches `0x4bf`. -/
theorem authorize_on (hfork : .shapella ≤ fork) {g issuer id : Nat} {signature : ByteArray}
    (hdata : message.data = revokeBySigCalldata issuer id signature)
    (hissuer : issuer < 2 ^ 160) (hid : id < 2 ^ 256) (hsig : signature.size < 2 ^ 31)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hcode : ¬HasCode state issuer)
    (hread : ∃ c, state.getCode (state.getAccount (toAddressMasked (w issuer))).codeHash = .ok c)
    (hauth : ecdsaAuthorizes issuer
      (digest message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat issuer id)
      signature)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : AUTHORIZE_GAS ≤ g) (hw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0xee [w REVOKE_BY_SIG_SELECTOR] 96 [(64, wordBytes (w 128))] g state
        substate .empty)
      (fun e => ∃ (g' size p : Nat) (x y z : U256) (st : TransactionState) (ss : Substate)
        (rd : ByteArray),
        g - AUTHORIZE_GAS ≤ g' ∧ ReadsAs st state ∧ ss.logs = substate.logs ∧
        96 ≤ size ∧
        Known CODE message 0x4bf
          [x, y, z, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR] size
          [(64, wordBytes (w p))] g' st ss rd e) := by
  intro bound runner meets e hk within
  unfold AUTHORIZE_GAS at hg ⊢
  let hash := digest message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat issuer id
  have hh : hash < 2 ^ 256 := by unfold hash digest; exact BitVec.isLt _
  obtain ⟨len, v, s, nz, eq⟩ := hauth
  obtain ⟨code, hc⟩ := hread
  have hz : w code.size = 0 := by
    have hz : code.size % 2 ^ 256 = 0 := by
      apply Classical.byContradiction
      intro h
      exact hcode ⟨code, hc, h⟩
    exact BitVec.eq_of_toNat_eq hz
  have hb : Fork.berlin ≤ fork := Nat.le_trans (by decide) hfork
  have cost := externalBaseCost_le hb
    (decide (toAddressMasked (w issuer) ∉ substate.accessedAddresses))
  obtain ⟨a, ra, ha⟩ :=
    (sigDecodeCanonical hfork hdata hissuer hid hsig (by omega)).toG.toHoare e hk
  rw [len] at ha
  obtain ⟨b, rb, hb'⟩ := (revocationDigest hfork hissuer hid (by omega)).toG.toHoare a ha
  obtain ⟨c, rc, hc'⟩ :=
    (issuerProbe (hash := hash) hfork hissuer (by omega)).toG.toHoare b hb'
  obtain ⟨d, rd, hd⟩ := (extcodesize_knownGA (addr := w issuer) hb
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hc rfl (by omega)).toG.toHoare c hc'
  rw [hz] at hd
  obtain ⟨f, rf, hf⟩ := (issuerFields (off := 132) hfork (by decide)
    (sigReadCanonical (j := 0) hdata (by omega)) (sigReadCanonical (j := 32) hdata (by omega))
    (sigReadCanonical (j := 64) hdata (by omega)) v s (by omega)).toG.toHoare d hd
  have vcost : (if beAt signature 64 1 = 27 then 151 else 171) ≤ 171 := by split <;> decide
  obtain ⟨i, ri, hi⟩ := (issuerInput hfork hh (beAt32_lt _ _) (beAt32_lt _ _)
    (by omega) (by omega)).toG.toHoare f hf
  have prefixRun := ra.trans (rb.trans (rc.trans (rd.trans (rf.trans ri))))
  have reads := (ReadsAs.refl state).recordAccountRead (toAddressMasked (w issuer))
  obtain ⟨j, rj, post⟩ := issuerCall hfork
    ⟨hrecover.1, codeHash_of_readsAs reads hrecover.2⟩ hdepth nz (by omega) (by omega)
    bound runner meets i hi (Nat.le_trans (prefixRun.gasHeld_le Step.gasHeld_le) within)
  have run :=
    (prefixRun.mono (fun h => StepBy.step (bound := bound) (runChild := runner) h)).trans rj
  rcases post with ⟨gas, st, ss, out, lower, same, logs, hj⟩ | fails
  · obtain ⟨last, rl, hl⟩ := (issuerReturn hissuer eq (by omega) (by omega)).toG.toHoare j hj
    have enough := issuerGasLeft (g := g) cost vcost lower
    exact ⟨last, run.trans (rl.mono fun h => .step h), .inl
      ⟨gas - 157, 736, 578, w hash, w 65, w 132, st, ss, out, enough, same.trans reads,
        logs, by decide, hl⟩⟩
  · exact ⟨j, run, .inr fails⟩

/-- Every successful path to the write decodes the arguments and authorizes the issuer. -/
theorem authorize_safe (hfork : .shapella ≤ fork) {bound : Nat}
    {runChild : MessageRunner fork Nat bound} (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {g : Nat} {evm : Evm fork Nat}
    (hdata : message.data.size < 2 ^ 32)
    (hrecover : PrecompileReady message state (toAddressMasked 1))
    (hpost : ∀ (g' size p : Nat) (x y z : U256) (st : TransactionState) (ss : Substate)
      (rd : ByteArray) (e : Evm fork Nat),
      ReadsAs st state → ss.logs = substate.logs → 96 ≤ size →
      argument message.data 0 < 2 ^ 160 →
      4 + argument message.data 2 + 32 + (bytesArgument message.data 2).size ≤
        message.data.size →
      Authorized message state (argument message.data 0) (argument message.data 1)
        (bytesArgument message.data 2) →
      Known CODE message 0x4bf
        [x, y, z, w (argument message.data 1), w (argument message.data 0), w 0x101,
          w REVOKE_BY_SIG_SELECTOR] size [(64, wordBytes (w p))] g' st ss rd e →
      Safe bound runChild Q e)
    (hk : Known CODE message 0xee [w REVOKE_BY_SIG_SELECTOR] 96 [(64, wordBytes (w 128))] g state
      substate .empty evm) :
    Safe bound runChild Q evm := by
  refine sigDecodeSafe hfork hdata ?_ hk
  intro gas off a hi hoff hb he ha
  subst off
  let issuer := argument message.data 0
  let id := argument message.data 1
  let hash := digest message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat issuer id
  have hh : hash < 2 ^ 256 := by unfold hash digest; exact BitVec.isLt _
  have hid : id < 2 ^ 256 := beAt32_lt _ _
  refine Safe.of_known (extra := 634) ha (revocationDigest hfork hi hid (by omega)) ?_
  intro n b h
  refine Safe.of_known (extra := 12) h (issuerProbe (hash := hash) hfork hi (by omega)) ?_
  intro m c hc
  have berlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hfork
  have cost := externalBaseCost_le berlin
    (decide (toAddressMasked (w issuer) ∉ substate.accessedAddresses))
  cases lookup : state.getCode (state.getAccount (toAddressMasked (w issuer))).codeHash with
  | error err =>
    exact extcodesize_missing (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) lookup hc
  | ok code =>
    refine Safe.of_known (extra := 3100) hc (extcodesize_knownGA berlin
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      lookup rfl (Nat.le_trans cost (by omega))) ?_
    intro k d hd
    have reads := (ReadsAs.refl state).recordAccountRead (toAddressMasked (w issuer))
    by_cases zero : w code.size = 0
    · have none : ¬HasCode state issuer := by
        rintro ⟨other, ho, nz⟩
        rw [lookup] at ho
        cases ho
        exact nz (congrArg BitVec.toNat zero)
      rw [zero] at hd
      refine issuerEoaSafe hfork (meets_precompile_of_runs meets) hi hh hdata hb he
        ⟨hrecover.1, codeHash_of_readsAs reads hrecover.2⟩ ?_ hd
      intro g' st ss rd next same logs auth hn
      exact hpost g' 736 578 _ _ _ st ss rd next (same.trans reads) logs (by decide) hi hb
        ⟨fun hcode => (none hcode).elim, fun _ => auth⟩ hn
    · have present : HasCode state issuer :=
        ⟨code, lookup, fun hz => zero (BitVec.eq_of_toNat_eq hz)⟩
      refine issuerContractSafe hfork meets reads zero hh hdata hb he ?_ hd
      intro g' size st ss rd next same logs room auth hn
      exact hpost g' size 546 _ _ _ st ss rd next same logs room hi hb
        ⟨fun _ => auth, fun no => (no present).elim⟩ hn

end AuthorizationRevocationRegistry
