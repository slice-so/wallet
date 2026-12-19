import P256KeyVerifier.Gas
import P256KeyVerifier.Proofs.BodyRun
import P256KeyVerifier.Proofs.Example
import P256KeyVerifier.Proofs.Passkey
import P256KeyVerifier.Proofs.BrowserRun
import BytecodeLogic.Call

/-!
# Soundness at any gas, and the decision with code at `CANARY`

`sound` and `decides_canary` join the dispatcher, the check of the key, the branch of a 64-byte
signature (`browser_safe`, `browser_on`), the branch of any other (`passkey_safe`, `passkey_on`)
and the return of the result word. `verifyGas_browser`, `verifyGas_passkey` and
`verifyGas_invalid` bound what each path spends by `verifyGas`. `decides_canary_hypotheses` and
`sound_hypotheses` show that the hypotheses hold together.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

variable {signature : ByteArray}

private theorem top_padded (n : Nat) : 1248 + (n + 31) / 32 * 32 = memoryTop n := by
  unfold memoryTop padded
  omega

/-- `verifyGas` covers the path of a 64-byte signature: the prefix, 57 and 6 around the branch,
the branch and the return. -/
theorem verifyGas_browser (h : signature.size = 64) :
    689 + KEY_GAS + (57 + BROWSER_GAS + 6) + growth 96 (memoryTop 64) + 200 +
      memoryGasCost (memoryTop 64) ≤ verifyGas signature := by
  rw [verifyGas, ite_eq_left h]
  decide

/-- `verifyGas` covers the path of any other signature: the prefix, 86 and 18 around the branch,
the branch and the return. -/
theorem verifyGas_passkey (h : signature.size ≠ 64) :
    689 + KEY_GAS + (86 + PASSKEY_GAS signature.size + 18) +
      growth 96 (memoryTop signature.size) + 200 + memoryGasCost (memoryTop signature.size) ≤
      verifyGas signature := by
  rw [verifyGas, ite_eq_right h, top_padded]
  have hg : growth 96 (memoryTop signature.size) ≤ memoryGasCost (memoryTop signature.size) :=
    body_growth (by unfold memoryTop; omega) (Nat.le_refl _)
  have hk : KEY_GAS = 301 := by decide
  have hp : PASSKEY_GAS signature.size ≤ 40950 + 4 * signature.size := by
    have h0 : passkeyRunGas 0 + WEBAUTHN_GAS 0 + 31 = 40950 := by decide
    unfold PASSKEY_GAS WEBAUTHN_GAS SOLADY_GAS passkeyRunGas at *
    omega
  omega

/-- `verifyGas` covers the path of a key that is not valid: the prefix, 35 and the return. -/
theorem verifyGas_invalid :
    689 + KEY_GAS + 35 + 200 + memoryGasCost (memoryTop signature.size) ≤ verifyGas signature := by
  by_cases h : signature.size = 64
  · rw [verifyGas, ite_eq_left h, h]
    decide
  · rw [verifyGas, ite_eq_right h, top_padded]
    have hk : KEY_GAS = 301 := by decide
    omega

/-- `verifyGas` of a signature below `2 ^ 31` bytes is a word. -/
theorem verifyGas_lt (hs : signature.size < 2 ^ 31) : verifyGas signature < 2 ^ 256 := by
  unfold verifyGas
  split
  · decide
  · have hw : wordCount (1248 + (signature.size + 31) / 32 * 32) ≤ 2 ^ 32 := by
      unfold wordCount ceil32 WORD_BYTES
      split <;> omega
    have h2 := Nat.pow_le_pow_left hw 2
    have h3 := Nat.div_le_self (wordCount (1248 + (signature.size + 31) / 32 * 32) ^ 2) 512
    have hc : memoryGasCost (1248 + (signature.size + 31) / 32 * 32) ≤
        2 ^ 32 * 3 + (2 ^ 32) ^ 2 := by
      unfold memoryGasCost
      exact Nat.add_le_add (Nat.mul_le_mul_right _ hw) (Nat.le_trans h3 h2)
    omega

/-- At any gas, a call of `verify` that ends with no error returns the word of acceptance or of
refusal, ends in a state that reads as the one it starts from, and accepts only what `accepts`
accepts with the answers of `p256Answers`. -/
theorem sound (hfork : .fusaka ≤ fork)
    {state : TransactionState} {substate : Substate}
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
 by
  have hsig61 : signature.size < 2 ^ 61 := Nat.lt_trans hsig (by decide)
  let Q := fun e : Evm fork Nat =>
    (e.output = resultWord true ∨ e.output = resultWord false) ∧ ReadsAs e.state state ∧
    (e.output = resultWord true → accepts (p256Answers message state) key hash signature)
  have post (b : Bool) (st : TransactionState) (hr : ReadsAs st state)
      (hb : b = true → accepts (p256Answers message state) key hash signature)
      (e : Evm fork Nat) (ho : e.output = resultWord b) (he : e.state = st) : Q e := by
    refine ⟨?_, he ▸ hr, fun ht => hb ?_⟩
    · cases b <;> simp [ho]
    · cases b
      · exact absurd (ho.symm.trans ht) (show resultWord false ≠ resultWord true by decide)
      · rfl
  refine processMessage_of_safe (Q := Q) (Nat.le_trans (by decide) hfork) hvalue hprecompile
    ?_ hrun herr
  have hk0 : Known CODE message 0 [] 0 [] message.gas state substate .empty
      (startFrame message state substate (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (at_startFrame hcode state substate)
  refine Safe.of_any (any_known (cost := 689 + KEY_GAS)
    (P := fun g g' => g - (689 + KEY_GAS) ≤ g')
    (fun _ hg => body_prefix hfork hvalue hdata hhash hkey hsig61 hg)) ?_ ⟨_, hk0⟩
  rintro e ⟨g, hk⟩
  obtain ⟨heq, hxy⟩ := body_key hdata
  by_cases hv : KeyValid key
  · obtain ⟨hx, hy, -⟩ := hxy hv
    rw [heq.mpr hv, hx, hy] at hk
    have hoff : sdOf key < 2 ^ 64 := by
      have := padded_lt key.size
      unfold sdOf
      omega
    obtain ⟨hfit, hslice⟩ := body_signature hdata
    have meets := meets_runs fork message.gas
    by_cases h64 : signature.size = 64
    · rw [h64] at hk hslice
      refine Safe.of_any (known_any (cost := 57) (fun _ hg => body_browser hg)) ?_ ⟨_, hk⟩
      rintro e' ⟨_, hk'⟩
      refine browser_safe hfork meets hhash (beAt32_lt key 0) (beAt32_lt key 32) hoff hslice
        (ReadsAs.refl state) hsha hp256 ?_ hk'
      rintro b last hb ⟨size, facts, hm, _, st, sub, rd, -, hr, hl⟩
      refine Safe.of_any (known_any (cost := 6) (fun _ hg => body_result hg)) ?_ ⟨_, hl⟩
      intro out hout
      refine body_finish_safe (by decide) hm (post b st hr ?_) hout
      exact fun h => ⟨hv, by rw [ite_eq_left h64]; exact hb h⟩
    · refine Safe.of_any (known_any (cost := 86)
        (fun _ hg => body_passkey hsig61 h64 hg)) ?_ ⟨_, hk⟩
      rintro e' ⟨_, hk'⟩
      refine passkey_safe hfork meets hhash (beAt32_lt key 0) (beAt32_lt key 32) hsig61 hoff
        hslice h64 hfit (by omega) (ReadsAs.refl state) hsha hzero hp256 hfallback ?_ hk'
      rintro b last hb ⟨size, facts, hm, _, st, sub, rd, -, hr, hl⟩
      refine Safe.of_any (known_any (cost := 12) (fun _ hg => body_join hg)) ?_ ⟨_, hl⟩
      intro mid hmid
      refine Safe.of_any (known_any (cost := 6) (fun _ hg => body_result hg)) ?_ hmid
      intro out hout
      refine body_finish_safe hsig61 hm (post b st hr ?_) hout
      exact fun h => ⟨hv, by rw [ite_eq_right h64]; exact hb h⟩
  · rw [Bool.eq_false_iff.mpr (mt heq.mp hv)] at hk
    refine Safe.of_any (known_any (cost := 35) (fun _ hg => body_invalid hg)) ?_ ⟨_, hk⟩
    intro out hout
    exact body_finish_safe hsig61 (body_initial_memory _) (post false state (ReadsAs.refl state)
      (by simp)) hout

/-- With code at `CANARY` and `verifyGas signature` gas, a call of `verify` ends with no error and
returns the word of acceptance exactly when `accepts` holds with P256VERIFY's decision. -/
theorem decides_canary (hfork : .fusaka ≤ fork)
    {state : TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 31)
    (hsha : PrecompileReady message state (toAddressMasked 2))
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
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
      (¬accepts precompileValid key hash signature → stopped.output = resultWord false) := by
  have hsig61 : signature.size < 2 ^ 61 := Nat.lt_trans hsig (by decide)
  have hinvalid := Nat.le_trans (verifyGas_invalid (signature := signature)) hgas
  refine body_process (P := accepts precompileValid key hash signature)
    hfork hcode hvalue hprecompile ?_
  refine HoareOn.seq (HoareOn.of_hoare
    (body_prefix_on hfork hvalue hdata hhash hkey hsig61 (by omega) hword)) ?_
  rintro bound run meets e ⟨g, hg, hw, hk⟩ within
  obtain ⟨heq, hxy⟩ := body_key hdata
  by_cases hv : KeyValid key
  · obtain ⟨hx, hy, hc⟩ := hxy hv
    rw [heq.mpr hv, hx, hy] at hk
    have hoff : sdOf key < 2 ^ 64 := by
      have := padded_lt key.size
      unfold sdOf
      omega
    obtain ⟨hfit, hslice⟩ := body_signature hdata
    by_cases h64 : signature.size = 64
    · have hbrowser := Nat.le_trans (verifyGas_browser h64) hgas
      rw [h64] at hk hslice
      refine HoareOn.seq (HoareOn.of_hoare (body_browser (g := g) (by omega)).toG.toHoare)
        (HoareOn.seq (browser_on hfork hhash (beAt32_lt key 0) (beAt32_lt key 32) hoff
          hslice hc hsha hp256 hcanary hdepth (by omega) (by omega))
          (HoareOn.of_hoare ?_)) bound run meets e hk within
      rintro last ⟨b, size, facts, hb, hm, g', st, sub, rd, hl, hr, hlast⟩
      have iff : b = true ↔ accepts precompileValid key hash signature := by
        rw [accepts, ite_eq_left h64, and_iff_right hv]
        exact hb
      exact Triple.seq (body_result (g := g') (by omega)).toG.toHoare
        (body_finish_on (by decide) hm (by omega) hr iff) last hlast
    · have hpasskey := Nat.le_trans (verifyGas_passkey h64) hgas
      refine HoareOn.seq (HoareOn.of_hoare
        (body_passkey (g := g) hsig61 h64 (by omega)).toG.toHoare)
        (HoareOn.seq (passkey_on hfork hhash (beAt32_lt key 0) (beAt32_lt key 32)
          hsig61 hoff hslice h64 hfit (by omega) hsha hp256 hfallback hcanary hdepth (by omega)
          (by omega))
          (HoareOn.of_hoare ?_)) bound run meets e hk within
      rintro last ⟨b, size, facts, hb, hm, g', st, sub, rd, hl, hr, hlast⟩
      have iff : b = true ↔ accepts precompileValid key hash signature := by
        rw [accepts, ite_eq_right h64, and_iff_right hv]
        exact hb
      exact Triple.seq (body_join (g := g') (by omega)).toG.toHoare
        (Triple.seq (body_result (by omega)).toG.toHoare
          (body_finish_on hsig61 hm (by omega) hr iff)) last hlast
  · rw [Bool.eq_false_iff.mpr (mt heq.mp hv)] at hk
    have iff : false = true ↔ accepts precompileValid key hash signature := by
      simp [accepts, hv]
    exact HoareOn.of_hoare (Triple.seq (body_invalid (g := g) (by omega)).toG.toHoare
      (body_finish_on hsig61 (body_initial_memory _) (by omega) (ReadsAs.refl state) iff))
      bound run meets e hk within

/-- For every key, hash and signature within the bounds, a message and a state meet every
hypothesis of `decides_canary`: `exampleMessage` with `verifyGas signature` gas, in
`exampleState`, which holds code at `CANARY` and at `FALLBACK_VERIFIER` only. -/
theorem decides_canary_hypotheses {fork : Fork} {key signature : ByteArray} {hash : Nat}
    (hh : hash < 2 ^ 256) (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 31) :
    ∃ (message : Message fork) (state : TransactionState),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      PrecompileReady message state (toAddressMasked 2) ∧
      PrecompileReady message state (toAddressMasked 0x100) ∧
      HasCode state FALLBACK_VERIFIER ∧ HasCode state CANARY ∧
      message.depth + 1 ≤ STACK_DEPTH_LIMIT ∧
      verifyGas signature ≤ message.gas ∧ message.gas < 2 ^ 256 := by
  obtain ⟨msg, st, hc, hd, hv, hp, -, -, -, sha, p256, -, hfb, hcan, hdepth, hg, hword⟩ :=
    example_hypotheses (fork := fork) hh hk (Nat.lt_trans hs (by decide)) (verifyGas_lt hs)
  exact ⟨msg, st, hc, hd, hv, hp, sha, p256, hfb, hcan, hdepth, hg, hword⟩

/-- For every key, hash and signature within the bounds, a message, a state and a run meet every
hypothesis of `sound`: the run that `decides_canary` gives for `exampleMessage` with
`verifyGas signature` gas, in `exampleState`. -/
theorem sound_hypotheses {fork : Fork} (hf : .fusaka ≤ fork)
    {key signature : ByteArray} {hash : Nat}
    (hh : hash < 2 ^ 256) (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 31) :
    ∃ (message : Message fork) (state : TransactionState) (substate : Substate)
      (stopped : Evm fork Nat),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      PrecompileReady message state (toAddressMasked 2) ∧
      PrecompileReady message state (toAddressMasked 0x100) ∧ ZeroReady message state ∧
      HasCode state FALLBACK_VERIFIER ∧
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none := by
  obtain ⟨msg, st, hc, hd, hv, hp, -, -, -, sha, p256, hz, hfb, hcan, hdepth, hg, hword⟩ :=
    example_hypotheses (fork := fork) hh hk (Nat.lt_trans hs (by decide)) (verifyGas_lt hs)
  obtain ⟨last, hrun, herr, -⟩ := decides_canary (substate := Substate.empty)
    hf hc hd hv hp hh hk hs sha p256 hfb hcan hdepth hg hword
  exact ⟨msg, st, Substate.empty, last, hc, hd, hv, hp, sha, p256, hz, hfb, hrun, herr⟩

end P256KeyVerifier
