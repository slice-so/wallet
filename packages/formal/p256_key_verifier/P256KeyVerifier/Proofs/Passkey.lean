import P256KeyVerifier.Proofs.PasskeyRun
import P256KeyVerifier.Proofs.WebauthnRunReturn
import P256KeyVerifier.Proofs.SoladyRun

/-!
# The passkey branch

WebAuthn checks the indices, calls Solady and probes on refusal. The outer verifier checks
the packed lengths and builds the two byte strings.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero toAddressMasked)
open EthLib.Cryptography.Hash (sha256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- WebAuthn setup, Solady and the longer return path. -/
def WEBAUTHN_GAS (n : Nat) : Nat := WEBAUTHN_START_GAS + SOLADY_GAS n + webauthnRunGas

/-- The payload has 66 fewer bytes than the signature. The final jump costs 31. -/
def PASSKEY_GAS (n : Nat) : Nat := passkeyRunGas n + WEBAUTHN_GAS (n - 66) + 31

/-- `WebAuthnValidation.verify` at `0x5e8`, return `0x33b`, at any gas: the check of the indices
(`_indicesAreSafe`), Solady's `WebAuthn.verify` and the probe on refusal. -/
theorem webauthn_safe (hfork : .fusaka ≤ fork) {bound : Nat}
    {runChild : MessageRunner fork Nat bound} (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {start : TransactionState} {h r s x y size g : Nat}
    {authenticatorData tail : ByteArray} {rest : List U256} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} {evm : Evm fork Nat}
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hn : authenticatorData.size + tail.size < 2 ^ 31)
    (hsize : size ≤ passkeyFmp authenticatorData.size tail.size + 63)
    (hroom : rest.length + 128 ≤ 1024) (hreads : ReadsAs state start)
    (hsha : PrecompileReady message start (toAddressMasked 2)) (hzero : ZeroReady message start)
    (hp256 : PrecompileReady message start (toAddressMasked 0x100))
    (hfallback : HasCode start FALLBACK_VERIFIER)
    (hpost : ∀ b evm', (b = true → PasskeyOk (p256Answers message start) x y h r s
        authenticatorData tail) →
      (∃ size' facts', FreeMemory (memoryTop (66 + authenticatorData.size + tail.size)) size'
        facts' ∧ After message start 0x33b (w (boolNat b) :: rest) size' facts' 0 evm') →
      Safe bound runChild Q evm')
    (hk : Known CODE message 0x5e8
      (w y :: w x :: w s :: w r :: 1#256 :: w CLIENT_DATA_AT :: w (authAt tail.size) :: w h ::
        827#256 :: rest)
      size (passkeyFacts h authenticatorData tail) g state substate rd evm) :
    Safe bound runChild Q evm := by
  let cost := WEBAUTHN_START_GAS + growth size (soladyFmp authenticatorData.size tail.size)
  refine Safe.of_any (HoareGA.low (webauthn_start (g := g + cost) hfork hh hr hs hn
    (by omega) (by unfold cost; omega))) ?_ ⟨cost, Known.addGas hk⟩
  rintro u ⟨_, _, -, ⟨_, ku⟩ | ⟨_, ku⟩⟩
  · have k := (Known.of_addGas ku).2
    refine Safe.of_known (extra := 31) k (webauthn_run_exit (by omega)) ?_
    intro gas e ke
    refine hpost false e (by simp) ⟨_, _, webauthn_run_empty hsize, _, _, _, _,
      Nat.zero_le _, hreads, ke.mono ?_⟩
    exact fun _ hq => List.mem_cons.mpr (.inl (List.mem_singleton.mp hq))
  · refine solady_safe hfork meets hh hr hs hx hy hn (solady_memory_bound hsize)
      (by simp [webRest, webFrame, webArgs]; omega) hreads hsha hzero hp256 ?_
      (Known.of_addGas ku).2
    rintro b v ok ⟨_, _, hf, hp, ha⟩
    exact webauthn_run_safe hfork meets hn hroom hfallback hf hp
      (fun z _ free after => hpost b z ok ⟨_, _, free, after⟩) ha

/-- `WebAuthnValidation.verify` with enough gas and code at `CANARY`. -/
theorem webauthn_on (hfork : .fusaka ≤ fork) {h r s x y size g : Nat}
    {authenticatorData tail : ByteArray} {rest : List U256} {state : TransactionState}
    {substate : Substate} {rd : ByteArray}
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hn : authenticatorData.size + tail.size < 2 ^ 31)
    (hsize : size ≤ passkeyFmp authenticatorData.size tail.size + 63)
    (hroom : rest.length + 128 ≤ 1024)
    (hsha : PrecompileReady message state (toAddressMasked 2))
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    (hfallback : HasCode state FALLBACK_VERIFIER)
    (hcanary : HasCode state CANARY) (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : WEBAUTHN_GAS (authenticatorData.size + tail.size) +
      growth size (memoryTop (66 + authenticatorData.size + tail.size)) ≤ g)
    (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0x5e8
        (w y :: w x :: w s :: w r :: 1#256 :: w CLIENT_DATA_AT :: w (authAt tail.size) :: w h ::
          827#256 :: rest)
        size (passkeyFacts h authenticatorData tail) g state substate rd)
      (fun evm => ∃ b size' facts',
        (b = true ↔ PasskeyOk precompileValid x y h r s authenticatorData tail) ∧
        FreeMemory (memoryTop (66 + authenticatorData.size + tail.size)) size' facts' ∧
        After message state 0x33b (w (boolNat b) :: rest) size' facts'
          (g - WEBAUTHN_GAS (authenticatorData.size + tail.size) -
            growth size (memoryTop (66 + authenticatorData.size + tail.size))) evm) := by
  intro bound runner meets evm hk within
  unfold WEBAUTHN_GAS at hg ⊢
  have grow := webauthn_run_growth (l := authenticatorData.size) (t := tail.size) hk.2.2.1
  obtain ⟨u, ru, gu, hu, branch⟩ := (webauthn_start hfork hh hr hs hn
    (by omega) (by omega)).toG.toHoare evm hk
  have hgu : u.gas ≤ evm.gas := ru.gasHeld_le Step.gasHeld_le
  have reach := ru.mono fun hs => StepBy.step (bound := bound) (runChild := runner) hs
  rcases branch with ⟨empty, ku⟩ | ⟨_, ku⟩
  · have budget : 31 ≤ webauthnRunGas := by decide
    obtain ⟨z, rz, kz⟩ := (webauthn_run_exit (by omega)).toG.toHoare u ku
    refine ⟨z, reach.trans (rz.mono fun hs => .step hs),
      .inl ⟨false, _, _, ⟨by simp, fun ok => by have := ok.2.2.1; omega⟩,
        webauthn_run_empty hsize, _, _, _, _, ?_, ReadsAs.refl _, kz.mono ?_⟩⟩
    · omega
    · exact fun _ hq => List.mem_cons.mpr (.inl (List.mem_singleton.mp hq))
  · have gu' := hgu
    rw [ku.1.2.2.2.2.2.2.1, hk.1.2.2.2.2.2.2.1] at gu'
    obtain ⟨v, rv, post⟩ := solady_on hfork hh hr hs hx hy hn (solady_memory_bound hsize)
      (by simp [webRest, webFrame, webArgs]; omega) hsha hp256 hcanary hdepth
      (by omega) (by omega) bound runner meets u ku (Nat.le_trans hgu within)
    have path := reach.trans rv
    rcases post with ⟨b, sz, fs, ok, hf, hp, _, _, _, _, hv, reads, kv⟩ | fails
    · have hgv : v.gas ≤ evm.gas := path.gasHeld_le StepBy.gasHeld_le
      have gv' := hgv
      rw [kv.1.2.2.2.2.2.2.1, hk.1.2.2.2.2.2.2.1] at gv'
      obtain ⟨z, rz, last⟩ := webauthn_run_on (b := b)
        (left := g - (WEBAUTHN_START_GAS + SOLADY_GAS (authenticatorData.size + tail.size) +
          webauthnRunGas) - growth size (memoryTop (66 + authenticatorData.size + tail.size)))
        hfork hn hroom hfallback hp256 hdepth hf hp reads (by omega) (by omega)
        bound runner meets v kv (Nat.le_trans hgv within)
      exact ⟨z, path.trans rz, last.imp_left fun ⟨_, free, after⟩ =>
        ⟨b, _, _, ok, free, after⟩⟩
    · exact ⟨v, path, .inr fails⟩

/-- `_verifyPasskey` at `0x1d6`, return `0xa4`, at any gas, for a signature that is not 64 bytes:
the length checks, the client data and the authenticator data in memory, then
`WebAuthnValidation.verify`. -/
theorem passkey_safe (hfork : .fusaka ≤ fork) {bound : Nat}
    {runChild : MessageRunner fork Nat bound} (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {start : TransactionState} {x y sL sO h kL kO g : Nat}
    {signature : ByteArray} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {evm : Evm fork Nat}
    (hh : h < 2 ^ 256) (hx : x < 2 ^ 256) (hy : y < 2 ^ 256) (hsL : sL < 2 ^ 61)
    (hsO : sO < 2 ^ 64) (hsig : slice message.data sO (sO + sL) = signature) (h64 : sL ≠ 64)
    (hfit : sO + sL ≤ message.data.size) (hn : sL - 66 < 2 ^ 31)
    (hreads : ReadsAs state start)
    (hsha : PrecompileReady message start (toAddressMasked 2)) (hzero : ZeroReady message start)
    (hp256 : PrecompileReady message start (toAddressMasked 0x100))
    (hfallback : HasCode start FALLBACK_VERIFIER)
    (hpost : ∀ b evm',
      (b = true → passkeyAccepts (p256Answers message start) x y h signature) →
      (∃ size' facts', FreeMemory (memoryTop sL) size' facts' ∧
        After message start 0xa4 (w (boolNat b) :: localsStack 1 y x sL sO h kL kO) size' facts'
          0 evm') →
      Safe bound runChild Q evm')
    (hk : Known CODE message 0x1d6
      (w y :: w x :: w sL :: w sO :: w h :: 164#256 :: localsStack 1 y x sL sO h kL kO)
      96 [(64, wordBytes (w 0x80))] g state substate rd evm) :
    Safe bound runChild Q evm := by
  have _ := h64
  have len : signature.size = sL := by rw [← hsig, slice, ByteArray.size_extract]; omega
  let cost := passkeyRunGas sL + growth 96 (memoryTop sL)
  refine Safe.of_any (HoareGA.low (passkey_run_start (g := g + cost)
    hfork hh hsL hsO hfit hsig hn (by unfold cost; omega))) ?_ ⟨cost, Known.addGas hk⟩
  rintro u ⟨_, _, -, ⟨_, ku⟩ | ⟨e, a, t, sz, he, fit, ha, ht, parts, limit, -, ku⟩⟩
  · exact hpost false u (by simp) ⟨_, _, passkey_run_initial sL, _, _, _, _, Nat.zero_le _,
      hreads, (Known.of_addGas ku).2⟩
  · refine webauthn_safe hfork meets hh (beAt32_lt _ _) (beAt32_lt _ _) hx hy (by omega)
      limit (by simp [passkeyReturn, localsStack, argsStack]) hreads hsha hzero hp256
      hfallback ?_ (Known.of_addGas ku).2
    rintro b v ok ⟨_, _, free, _, _, _, _, -, reads, kv⟩
    rw [parts] at free
    refine Safe.of_known (extra := 31) kv (passkey_run_exit (by omega)) ?_
    intro gas z kz
    exact hpost b z (fun yes => (passkey_run_spec len he fit ha ht).mpr (ok yes))
      ⟨_, _, free, _, _, _, _, Nat.zero_le _, reads, kz⟩

/-- `_verifyPasskey` with enough gas and code at `CANARY`. -/
theorem passkey_on (hfork : .fusaka ≤ fork) {x y sL sO h kL kO g : Nat} {signature : ByteArray}
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hh : h < 2 ^ 256) (hx : x < 2 ^ 256) (hy : y < 2 ^ 256) (hsL : sL < 2 ^ 61)
    (hsO : sO < 2 ^ 64) (hsig : slice message.data sO (sO + sL) = signature) (h64 : sL ≠ 64)
    (hfit : sO + sL ≤ message.data.size) (hn : sL - 66 < 2 ^ 31)
    (hsha : PrecompileReady message state (toAddressMasked 2))
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    (hfallback : HasCode state FALLBACK_VERIFIER)
    (hcanary : HasCode state CANARY) (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : PASSKEY_GAS sL + growth 96 (memoryTop sL) ≤ g) (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0x1d6
        (w y :: w x :: w sL :: w sO :: w h :: 164#256 :: localsStack 1 y x sL sO h kL kO)
        96 [(64, wordBytes (w 0x80))] g state substate rd)
      (fun evm => ∃ b size' facts',
        (b = true ↔ passkeyAccepts precompileValid x y h signature) ∧
        FreeMemory (memoryTop sL) size' facts' ∧
        After message state 0xa4 (w (boolNat b) :: localsStack 1 y x sL sO h kL kO) size' facts'
          (g - PASSKEY_GAS sL - growth 96 (memoryTop sL)) evm) := by
  intro bound runner meets evm hk within
  have _ := h64
  have len : signature.size = sL := by rw [← hsig, slice, ByteArray.size_extract]; omega
  unfold PASSKEY_GAS at hg ⊢
  obtain ⟨u, ru, gu, hu, branch⟩ := (passkey_run_start hfork hh hsL hsO hfit hsig hn
    (by omega)).toG.toHoare evm hk
  have reach := ru.mono fun hs => StepBy.step (bound := bound) (runChild := runner) hs
  rcases branch with ⟨short, ku⟩ | ⟨e, a, t, sz, he, fit, ha, ht, parts, limit, gas, ku⟩
  · refine ⟨u, reach, .inl ⟨false, _, _, ⟨by simp, fun ok =>
      False.elim (passkey_run_short len short ok)⟩, passkey_run_initial sL,
      _, _, _, _, ?_, ReadsAs.refl _, ku⟩⟩
    omega
  · have hgu : u.gas ≤ evm.gas := ru.gasHeld_le Step.gasHeld_le
    have gu' := hgu
    rw [ku.1.2.2.2.2.2.2.1, hk.1.2.2.2.2.2.2.1] at gu'
    have payload : a.size + t.size = sL - 66 := by omega
    obtain ⟨v, rv, post⟩ := webauthn_on (authenticatorData := a) (tail := t) hfork hh
      (beAt32_lt _ _) (beAt32_lt _ _) hx hy (by omega) limit
      (by simp [passkeyReturn, localsStack, argsStack]) hsha hp256 hfallback hcanary hdepth
      (by rw [parts, payload]; omega) (by omega) bound runner meets u ku (Nat.le_trans hgu within)
    rcases post with ⟨b, _, _, ok, free, _, _, _, _, hv, reads, kv⟩ | fails
    · rw [parts] at free hv
      rw [payload] at hv
      obtain ⟨z, rz, kz⟩ := (passkey_run_exit (by omega)).toG.toHoare v kv
      refine ⟨z, (reach.trans rv).trans (rz.mono fun hs => .step hs),
        .inl ⟨b, _, _, ok.trans (passkey_run_spec len he fit ha ht).symm, free,
          _, _, _, _, ?_, reads, kz⟩⟩
      omega
    · exact ⟨v, reach.trans rv, .inr fails⟩

end P256KeyVerifier
