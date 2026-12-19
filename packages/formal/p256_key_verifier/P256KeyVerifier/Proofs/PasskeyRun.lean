import P256KeyVerifier.Proofs.WebauthnRun
import P256KeyVerifier.Proofs.Base64

/-!
# From a packed passkey to the WebAuthn arguments

The two slices partition the payload. The gas bound includes both copies and the allocation
of the encoded challenge.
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

/-- The specification after the length checks. -/
theorem passkey_run_spec {sig a t : ByteArray} {p : ByteArray → Bool} {n e : Nat}
    (hlen : sig.size = n) (he : e = 66 + beAt sig 64 2) (hf : e ≤ n)
    (ha : slice sig 66 e = a) (ht : slice sig e sig.size = t) :
    passkeyAccepts p x y h sig ↔ PasskeyOk p x y h (beAt sig 0 32) (beAt sig 32 32) a t := by
  subst e a t
  exact ⟨fun hp => hp.2.2, fun hp => ⟨by omega, by omega, hp⟩⟩

/-- Each payload byte belongs to exactly one of the two slices. -/
theorem passkey_run_length {sig a t : ByteArray} {n e : Nat}
    (hlen : sig.size = n) (he : e = 66 + beAt sig 64 2) (hf : e ≤ n)
    (ha : slice sig 66 e = a) (ht : slice sig e sig.size = t) :
    66 + a.size + t.size = n := by
  rw [← ha, ← ht, slice, slice, ByteArray.size_extract, ByteArray.size_extract]
  omega

/-- A failed length check leaves the initial pointer and precludes acceptance. -/
theorem passkey_run_short {sig : ByteArray} {p : ByteArray → Bool} {n : Nat}
    (hlen : sig.size = n) (hf : n < 66 + beAt sig 64 2) :
    ¬passkeyAccepts p x y h sig := fun hp => Nat.not_le.mpr hf (hlen ▸ hp.2.1)

/-- The initial free pointer has room for a refusal. -/
theorem passkey_run_initial (n : Nat) :
    FreeMemory (memoryTop n) 96 [(64, wordBytes (w 128))] := by
  unfold memoryTop
  exact ⟨128, by decide, by omega, by omega, rfl⟩

/-- The fixed layout cost and at most one copy word per payload byte. -/
def passkeyRunGas (n : Nat) : Nat := PASSKEY_START_GAS + BASE64_GAS + 1430 + 3 * n

/-- The clearing store stays within the bound at entry to WebAuthn. -/
theorem passkey_run_bound (l t : Nat) :
    memSize (memSize 288 (288 + 107)) (passkeyEnd l t) ≤ passkeyFmp l t + 63 := by
  apply passkey_memory_bound
  change 416 ≤ _
  unfold passkeyFmp authAt CLIENT_DATA_AT
  omega

/-- The length checks, Base64 and the layout form one segment without messages. -/
theorem passkey_run_start (hfork : .fusaka ≤ fork) {n off kL kO : Nat} {sig : ByteArray}
    (hh : h < 2 ^ 256) (hl : n < 2 ^ 61) (ho : off < 2 ^ 64)
    (hd : off + n ≤ message.data.size) (hsig : slice message.data off (off + n) = sig)
    (hn : n - 66 < 2 ^ 31) (hg : passkeyRunGas n + growth 96 (memoryTop n) ≤ g) :
    HoareGA fork (Known CODE message 0x1d6
      (w y :: w x :: w n :: w off :: w h :: 164#256 :: localsStack 1 y x n off h kL kO)
      96 [(64, wordBytes (w 128))] g state substate rd)
      (fun evm => ∃ gas, g - passkeyRunGas n - growth 96 (memoryTop n) ≤ gas ∧
        ((n < 66 + beAt sig 64 2 ∧ Known CODE message 0xa4
          (0 :: localsStack 1 y x n off h kL kO) 96 [(64, wordBytes (w 128))]
          gas state substate rd evm) ∨
        (∃ e a t sz, e = 66 + beAt sig 64 2 ∧ e ≤ n ∧ slice sig 66 e = a ∧
          slice sig e sig.size = t ∧ 66 + a.size + t.size = n ∧
          sz ≤ passkeyFmp a.size t.size + 63 ∧
          g - passkeyRunGas n - growth 96 (memoryTop n) + growth sz (memoryTop n) ≤ gas ∧
          Known CODE message 0x5e8
            (webArgs h (beAt sig 0 32) (beAt sig 32 32) x y t.size
              (passkeyReturn e y x n off h kL kO))
            sz (passkeyFacts h a t) gas state substate rd evm))) := by
  intro evm hk
  unfold passkeyRunGas at hg ⊢
  rw [show PASSKEY_START_GAS + BASE64_GAS + 1430 = 4157 by decide] at hg ⊢
  have h₁ := growth_add (s := 96) (a := 288) (b := memoryTop n)
    (by decide) (by unfold memoryTop; omega)
  change growth 96 288 + growth 288 (memoryTop n) = _ at h₁
  have gasStart : PASSKEY_START_GAS = 700 := rfl
  have gasBase : BASE64_GAS = 2027 := rfl
  obtain ⟨u, ru, gu, hu, short | ⟨fit, ku⟩⟩ :=
    passkey_start hfork hh hl ho hsig (by omega) evm hk
  · refine ⟨u, ru, gu, ?_, .inl short⟩
    omega
  let e := 66 + beAt sig 64 2
  let a := slice sig 66 e
  let t := slice sig e sig.size
  have len : sig.size = n := by rw [← hsig, slice, ByteArray.size_extract]; omega
  have parts : 66 + a.size + t.size = n := passkey_run_length len rfl fit rfl rfl
  have h₂ := growth_add (s := 288) (a := 288 + 107) (b := memoryTop n)
    (by decide) (by unfold memoryTop; omega)
  obtain ⟨v, rv, gv, hv, kv⟩ := base64_block (f := 288) (ret := 615) (data := 224)
    (rest := passkeyRest e y x n off h kL kO) hfork hh (.inl rfl) (by decide)
    (passkey_prefix_below h) (by simp [prefixFacts])
    (by simp [passkeyRest, localsStack, argsStack]) (by simp [prefixFacts]) (by omega) u ku
  have h₃ := growth_add (s := memSize 288 (288 + 107)) (a := passkeyEnd a.size t.size)
    (b := memoryTop n) (by decide) (by
      have := le_padded n
      unfold passkeyEnd authAt CLIENT_DATA_AT memoryTop
      omega)
  have cost : PASSKEY_LAYOUT_GAS a.size t.size ≤ 1430 + 3 * n := by
    unfold PASSKEY_LAYOUT_GAS SELECT_GAS SLICE_GAS PACKED_GAS TAIL_GAS AUTH_GAS SCALAR_GAS
    unfold wordCount ceil32 WORD_BYTES
    split <;> split <;> omega
  obtain ⟨z, rz, gz, hz, kz⟩ := passkey_layout (a := a) (t := t) (endAt := e)
    hfork hl ho hd hsig rfl fit rfl rfl (by omega) (passkey_packed_inputs h) (by omega) v kv
  refine ⟨z, ru.trans (rv.trans rz), gz, ?_, .inr
    ⟨e, a, t, _, rfl, fit, rfl, rfl, parts, passkey_run_bound _ _, ?_, kz⟩⟩ <;> omega

end P256KeyVerifier
