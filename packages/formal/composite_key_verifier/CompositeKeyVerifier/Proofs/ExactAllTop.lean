import CompositeKeyVerifier.Proofs.ExactAll
import CompositeKeyVerifier.Proofs.ExactTop

/-!
# `verify` decides every key whose verifiers settle, with enough gas

`verify_decides`: a call of `verify(key, hash, signature)` with `verifyGasWith need key signature`
gas, room for one more frame, ECRECOVER at address 1 and each verifier settling with `need` gas on
each call data that the call can send it (`VerifiersSettle`), ends with no error, leaves a state
that reads as the one it started from, and returns the word of acceptance exactly when `accepts`
holds, with `verifierAnswers` as what each verifier answers.

The code from the start of the frame (`verify_on_all`) is the dispatcher and the decoder
(`entry`), then the header: a malformed one is refused (`header_refuses`), a valid one leads to the
loop (`to_head`), which `loop_all` runs. The run sends only messages of `ToMember`, on which the
runner of `processMessage` never fails (`not_failsOn_member`), so the run ends in a frame
(`SpecOn.runFrame`).
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- From the start of the frame, with `verifyGasWith need key signature` gas: the run returns what
`verifyWalk` returns with the check that `signs` gives with `verifierAnswers`, with a state that
reads as `state`. -/
theorem verify_on_all (hfork : .shapella ≤ fork) {state : TransactionState}
    {substate : Substate} {key signature : ByteArray} {hash need : Nat} (hv : message.value = 0)
    (hdata : message.data = verifyCalldata key hash signature) (hh : hash < 2 ^ 256)
    (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61)
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hsettle : VerifiersSettle message state key hash signature need)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT) {gas : Nat}
    (hg : verifyGasWith need key signature ≤ gas) (hgw : gas < 2 ^ 256) :
    HoareOn fork RunsBoth (ToMember message state need)
      (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Done state (verifyWalk (fun member entry =>
        signs (verifierAnswers message state) member
          (digest message.currentTarget.toU256.toNat hash) entry) key signature)) := by
  have hkp := padded_lt key.size
  have hsp := padded_lt signature.size
  have hsel : beAt message.data 0 32 / 2 ^ 224 = VERIFY_SELECTOR := by
    have h := beAt_div (verifyCalldata key hash signature) 0 4 28
    rw [beAt_selector] at h
    rw [hdata]
    simp only [Nat.reduceAdd, Nat.reducePow] at h ⊢
    exact h
  have h4 : beAt message.data 4 32 = 0x60 := by rw [hdata, beAt_keyOffset]
  have h36 : beAt message.data 36 32 = hash := by
    rw [hdata, beAt_hash, Nat.mod_eq_of_lt hh]
  have h68 : beAt message.data 68 32 = 0x80 + padded key.size := by
    rw [hdata, beAt_sigOffset _ _ _ (by omega), sigOffset]
  have h100 : beAt message.data 100 32 = key.size := by
    rw [hdata, beAt_keyLength, Nat.mod_eq_of_lt (by omega)]
  have hsl : beAt message.data (4 + (128 + padded key.size)) 32 = signature.size := by
    have := beAt_sigLength key hash signature
    rw [sigOffset, Nat.mod_eq_of_lt (by omega)] at this
    rw [hdata]; exact this
  have hcds : message.data.size = 0xa4 + padded key.size + padded signature.size := by
    rw [hdata, size_verifyCalldata, sigOffset]; omega
  have hcb := (byteAtOrZero key 1).toNat_lt
  have htb := (byteAtOrZero key 0).toNat_lt
  unfold verifyGasWith at hg
  refine HoareOn.seq (HoareOn.of_hoare (entry hfork hv hsel h4 h36 h68 h100 hsl hcds
    (le_padded _) (le_padded _) (by omega) (by omega) (by omega))) ?_
  by_cases hgood : HeaderValid key
  · -- A valid header: the digest, then the loop over the members.
    obtain ⟨h2, h1, hct⟩ := hgood
    have ht := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 0)
      (by omega)
    have hc := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 1)
      (by omega)
    rw [Nat.add_zero] at ht
    rw [← hdata] at ht hc
    have hwalk : verifyWalk (fun member entry =>
        signs (verifierAnswers message state) member
          (digest message.currentTarget.toU256.toNat hash) entry) key signature =
        walk (fun member entry => signs (verifierAnswers message state) member
          (digest message.currentTarget.toU256.toNat hash) entry) key signature
          (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat 0 2 0 0 := by
      unfold verifyWalk
      simp only [show ¬key.size < 2 by omega, show ¬((byteAtOrZero key 0).toNat = 0 ∨
        (byteAtOrZero key 1).toNat < (byteAtOrZero key 0).toNat) by omega, ↓reduceIte]
    rw [hwalk]
    have hdg := (keccak (beBytes 2 0x1901 ++
      word (keccak (word DOMAIN_TYPEHASH ++ word NAME_HASH ++ word VERSION_HASH ++
        word message.currentTarget.toU256.toNat)).toNat ++
      word (keccak (word APPROVAL_TYPEHASH ++ word hash)).toNat)).isLt
    have hb : HeadBounds 0 0 0 2 (byteAtOrZero key 1).toNat (byteAtOrZero key 0).toNat
        signature.size (sdOf key) key.size (digest message.currentTarget.toU256.toNat hash) :=
      ⟨by omega, by omega, by unfold sdOf; omega, by decide, by decide, by decide, by decide, hcb,
        htb, hdg⟩
    refine HoareOn.seq (HoareOn.of_hoare (to_head hfork (by omega) h2 (by omega) hct ht hc htb hcb
      hh (by omega)).toG.toHoare) ?_
    exact loop_all hfork hdata hpre hdepth hcode1 rfl rfl hsettle _ 0 2 0 0 482 512 (by omega)
      (Nat.zero_le _) (Nat.zero_le _) rfl hb h2 (Nat.zero_le _) (by omega) (by omega) (by omega)
      (by omega) (by omega) _ state substate .empty (ReadsAs.refl state) (by omega) (by omega)
  · -- A malformed header: `verify` refuses.
    have hwalk : verifyWalk (fun member entry =>
        signs (verifierAnswers message state) member
          (digest message.currentTarget.toU256.toNat hash) entry) key signature = false := by
      unfold verifyWalk HeaderValid at *
      by_cases h2 : key.size < 2
      · simp [h2]
      · have : (byteAtOrZero key 0).toNat = 0 ∨
            (byteAtOrZero key 1).toNat < (byteAtOrZero key 0).toNat := by omega
        simp [h2, this]
    rw [hwalk]
    refine HoareOn.of_hoare (Triple.consequence (header_refuses hfork (by omega) ?_ rfl rfl
      (div248_lt _ _) (div248_lt _ _) (by omega)) (fun _ h => h) fun e he =>
        ⟨state, substate, ReadsAs.refl state, he.2⟩)
    by_cases h2 : 2 ≤ key.size
    · right
      have ht := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 0)
        (by omega)
      have hc := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 1)
        (by omega)
      rw [Nat.add_zero] at ht
      have ht' : beAt message.data 132 32 / 2 ^ 248 = (byteAtOrZero key 0).toNat := by
        rw [hdata]; exact ht
      have hc' : beAt message.data 133 32 / 2 ^ 248 = (byteAtOrZero key 1).toNat := by
        rw [hdata]; exact hc
      rw [ht', hc']
      unfold HeaderValid at hgood
      omega
    · left; omega

/-- A call of `verify(key, hash, signature)` with `verifyGasWith need key signature` gas, whose
verifiers settle with `need` gas on the call data that it can send them, ends with no error, leaves
a state that reads as the one it started from, and returns the word of acceptance when `accepts`
holds and the word of refusal otherwise, with `verifierAnswers` as what each verifier answers. -/
theorem verify_decides {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : State.TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat} {need : Nat}
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hsettle : VerifiersSettle message state key hash signature need)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hgas : verifyGasWith need key signature ≤ message.gas) (hword : message.gas < 2 ^ 256) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ ReadsAs stopped.state state ∧
      (accepts (verifierAnswers message state) message.currentTarget.toU256.toNat key hash
          signature → stopped.output = resultWord true) ∧
      (¬accepts (verifierAnswers message state) message.currentTarget.toU256.toNat key hash
          signature → stopped.output = resultWord false) := by
  have hspec : SpecOn fork RunsBoth (ToMember message state need)
      (Known CODE message 0 [] 0 [] message.gas state substate .empty)
      (Done state (verifyWalk (fun member entry =>
        signs (verifierAnswers message state) member
          (digest message.currentTarget.toU256.toNat hash) entry) key signature)) :=
    HoareOn.consequence (verify_on_all hfork hvalue hdata hhash hkey hsig hpre hcode1 hsettle
      hdepth hgas hword) (fun _ h => h) fun _ ⟨st, sub, hr, hret⟩ => ⟨hret.1, st, sub, hr, hret⟩
  have hk0 : Known CODE message 0 [] 0 [] message.gas state substate .empty
      (startFrame message (startState fork message state) substate
        (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (by
      rw [startState_of_shapella hfork]; exact at_startFrame hcode state substate)
  rcases SpecOn.runFrame (bound := message.gas) (runChild := processRunner fork message.gas) hspec
      (meetsOk_runsBoth message.gas) hk0
      (Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) with
    ⟨stopped, hrun, st, sub, hr, -, herr, hout, hst, -⟩ |
      ⟨after, caller, msg, resume, lt, e, -, running, sent, hS, ran, -⟩
  · have hmap := processMessage_map_val (Meter := Nat) (state := state) (substate := substate)
      (meter := GasMeter.start message.gas message.reservoir)
      (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) (by rw [hvalue]; simp)
      hprecompile hrun
    have hiff := verifyWalk_iff_accepts (verifierAnswers message state)
      message.currentTarget.toU256.toNat hash key signature
    refine ⟨stopped, by rw [hmap]; simp [Except.map, rollbackOnError_of_error_eq_none herr],
      herr, hst ▸ hr, fun h => ?_, fun h => ?_⟩
    · rw [hout, hiff.mpr h]
    · rw [hout]
      cases hb : verifyWalk (fun member entry =>
        signs (verifierAnswers message state) member
          (digest message.currentTarget.toU256.toNat hash) entry) key signature
      · rfl
      · exact absurd (hiff.mp hb) h
  · exact absurd ⟨running, caller, msg, resume, sent, hS, lt, e, ran⟩ not_failsOn_member

end CompositeKeyVerifier.Exact
