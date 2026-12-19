import P256KeyVerifier.Proofs.WebauthnRun

/-!
# Returning a WebAuthn decision

Success returns directly. Refusal runs the availability probe before returning zero.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {rd : ByteArray} {size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)} {h r s x y : Nat}

variable {l t : Nat} {start : TransactionState}

/-- Both return branches fit in two return blocks, one probe and the final jump. -/
def webauthnRunGas : Nat := 2 * WEBAUTHN_RETURN_GAS + PROBE_GAS + 31

private theorem probeRoom (hn : l + t < 2 ^ 31)
    (hf : FreeMemory (memoryTop (66 + l + t)) size facts)
    (hp : facts = [(64, wordBytes (w (soladyFmp l t + 108)))]) :
    let m := soladyFmp l t + 108
    128 ≤ m ∧ m + 160 < 2 ^ 32 ∧ size < 2 ^ 64 ∧ Below m facts ∧
      FreeMemory (memoryTop (66 + l + t)) (memSize size (m + 160)) facts := by
  obtain ⟨_, _, _, hs, _⟩ := hf
  subst facts
  dsimp only
  have limits : 128 ≤ soladyFmp l t ∧ soladyFmp l t + 108 + 160 < 2 ^ 32 ∧
      soladyFmp l t + 108 + 160 + 31 ≤ memoryTop (66 + l + t) ∧
      memoryTop (66 + l + t) < 2 ^ 64 := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT memoryTop padded
    omega
  exact ⟨by omega, by omega, by omega, ⟨by left, fun _ hq => .inl (List.mem_singleton.mp hq)⟩,
    _, by omega, by omega, memSize_le hs (by omega), rfl⟩

/-- At any gas, a normal return preserves the decision and the free pointer. -/
theorem webauthn_run_safe (hfork : .fusaka ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets Runs runner)
    {Q : Evm fork Nat → Prop} {evm : Evm fork Nat} {b : Bool}
    (hn : l + t < 2 ^ 31) (hroom : rest.length + 128 ≤ 1024)
    (hfallback : HasCode start FALLBACK_VERIFIER)
    (hf : FreeMemory (memoryTop (66 + l + t)) size facts)
    (hp : facts = [(64, wordBytes (w (soladyFmp l t + 108)))])
    (post : ∀ e sz, FreeMemory (memoryTop (66 + l + t)) sz facts →
      After message start 0x33b (w (boolNat b) :: rest) sz facts 0 e → Safe bound runner Q e)
    (ha : After message start 0x950
      (w (boolNat b) :: webRest (challengeAt l t) h r s x y t rest) size facts 0 evm) :
    Safe bound runner Q evm := by
  obtain ⟨gas, st, ss, out, -, reads, hk⟩ := ha
  have room : (webArgs h r s x y t rest).length + 20 ≤ 1024 := by simp [webArgs]; omega
  unfold webRest at hk
  cases b
  · refine Safe.of_any (HoareGA.low (webauthn_probe (g := gas + WEBAUTHN_RETURN_GAS)
      room (by omega))) ?_ ⟨WEBAUTHN_RETURN_GAS, Known.addGas hk⟩
    rintro u ⟨k, _, -, ku⟩
    obtain ⟨hm, hm', hs, hb, hf'⟩ := probeRoom hn hf hp
    refine probe_safe hfork meets hm hm' hb hs reads hfallback ?_ (Known.of_addGas ku).2
    rintro v ⟨gv, _, _, _, -, rv, kv⟩
    refine Safe.of_any (HoareGA.low (webauthn_refusal (g := gv + WEBAUTHN_RETURN_GAS)
      room (by omega))) ?_ ⟨WEBAUTHN_RETURN_GAS, Known.addGas kv⟩
    rintro z ⟨_, _, -, kz⟩
    refine Safe.of_known (extra := 31) (Known.of_addGas kz).2
      (webauthn_run_exit (by omega)) ?_
    exact fun _ e he => post e _ hf' ⟨_, _, _, _, Nat.zero_le _, rv, he⟩
  · refine Safe.of_any (HoareGA.low (webauthn_success (g := gas + WEBAUTHN_RETURN_GAS)
      room (by omega))) ?_ ⟨WEBAUTHN_RETURN_GAS, Known.addGas hk⟩
    rintro z ⟨_, _, -, kz⟩
    refine Safe.of_known (extra := 31) (Known.of_addGas kz).2
      (webauthn_run_exit (by omega)) ?_
    exact fun _ e he => post e _ hf ⟨_, _, _, _, Nat.zero_le _, reads, he⟩

/-- With gas for the probe, either branch returns the original decision. -/
theorem webauthn_run_on (hfork : .fusaka ≤ fork) {b : Bool} {left : Nat}
    (hn : l + t < 2 ^ 31) (hroom : rest.length + 128 ≤ 1024)
    (hfallback : HasCode start FALLBACK_VERIFIER)
    (hp256 : PrecompileReady message start (toAddressMasked 0x100))
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hf : FreeMemory (memoryTop (66 + l + t)) size facts)
    (hp : facts = [(64, wordBytes (w (soladyFmp l t + 108)))])
    (reads : ReadsAs state start)
    (hg : left + webauthnRunGas + growth size (memoryTop (66 + l + t)) ≤ g)
    (hw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0x950 (w (boolNat b) :: webRest (challengeAt l t) h r s x y t rest)
        size facts g state substate rd)
      (fun e => ∃ sz, FreeMemory (memoryTop (66 + l + t)) sz facts ∧
        After message start 0x33b (w (boolNat b) :: rest) sz facts left e) := by
  intro bound runner meets evm hk within
  have room : (webArgs h r s x y t rest).length + 20 ≤ 1024 := by simp [webArgs]; omega
  unfold webRest at hk
  unfold webauthnRunGas at hg
  cases b
  · obtain ⟨u, ru, gu, hu, ku⟩ := (webauthn_probe room (by omega)).toG.toHoare evm hk
    obtain ⟨hm, hm', _, hb, hf'⟩ := probeRoom hn hf hp
    obtain ⟨code, hc, nz⟩ := hfallback
    have hc' : HasCode state FALLBACK_VERIFIER :=
      ⟨code, (codeRead reads (w FALLBACK_VERIFIER)).trans hc, nz⟩
    have ready : PrecompileReady message state (toAddressMasked 0x100) :=
      ⟨hp256.1, codeHash_of_readsAs reads hp256.2⟩
    have hgu : u.gas ≤ evm.gas := ru.gasHeld_le Step.gasHeld_le
    have gu' := hgu
    rw [ku.1.2.2.2.2.2.2.1, hk.1.2.2.2.2.2.2.1] at gu'
    have htop : soladyFmp l t + 108 + 160 ≤ memoryTop (66 + l + t) := by
      unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT memoryTop padded
      omega
    have grow := growth_add hk.2.2.1 htop
    obtain ⟨v, rv, post⟩ := probe_on hfork hm hm' hb
      (by simp only [List.length_cons]; omega) hc' ready hdepth (by omega) (by omega)
      bound runner meets u ku (Nat.le_trans hgu within)
    have reach := (ru.mono fun hs => StepBy.step hs).trans rv
    rcases post with ⟨_, _, _, _, hv, reads', kv⟩ | fails
    · obtain ⟨z, rz, _, hz, kz⟩ := (webauthn_refusal room (by omega)).toG.toHoare v kv
      obtain ⟨e, re, ke⟩ := (webauthn_run_exit (by omega)).toG.toHoare z kz
      refine ⟨e, reach.trans ((rz.trans re).mono fun hs => .step hs),
        .inl ⟨_, hf', _, _, _, _, ?_, reads'.trans reads, ke⟩⟩
      omega
    · exact ⟨v, reach, .inr fails⟩
  · obtain ⟨u, ru, _, hu, ku⟩ := (webauthn_success room (by omega)).toG.toHoare evm hk
    obtain ⟨e, re, ke⟩ := (webauthn_run_exit (by omega)).toG.toHoare u ku
    refine ⟨e, (ru.trans re).mono fun hs => .step hs,
      .inl ⟨_, hf, _, _, _, _, ?_, reads, ke⟩⟩
    omega

end P256KeyVerifier
