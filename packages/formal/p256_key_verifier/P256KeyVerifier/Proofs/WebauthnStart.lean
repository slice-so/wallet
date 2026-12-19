import P256KeyVerifier.Proofs.WebauthnData
import P256KeyVerifier.Proofs.WebauthnStruct

/-!
# WebAuthnValidation.verify through the call of Solady

The index check decides whether to allocate the challenge and struct.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- Index checks, packed challenge and struct. -/
def WEBAUTHN_START_GAS : Nat := WEB_INDEX_GAS + CHALLENGE_GAS + STRUCT_GAS

/-- The struct ends at the free pointer. Memory rounds that end to a word boundary. -/
theorem solady_memory_bound {size l t : Nat} (hs : size ≤ passkeyFmp l t + 63) :
    memSize size (soladyFmp l t) ≤ soladyFmp l t + 31 := by
  apply memSize_le _ (Nat.le_refl _)
  unfold soladyFmp structAt challengeAt
  omega

-- The two branches share the index check and telescope three memory expansions.
set_option maxHeartbeats 1300000 in
/-- The empty tail returns false. Otherwise the Solady frame holds the challenge and struct. -/
theorem webauthn_start (hfork : .fusaka ≤ fork) {h r s x y size g : Nat}
    {a t : ByteArray} {rest : List U256} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256)
    (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 36 ≤ 1024)
    (hg : WEBAUTHN_START_GAS + growth size (soladyFmp a.size t.size) ≤ g) :
    HoareGA fork
      (Known CODE message 0x5e8 (webArgs h r s x y t.size rest)
        size (passkeyFacts h a t) g state substate rd)
      (fun e => ∃ g', g - WEBAUTHN_START_GAS - growth size (soladyFmp a.size t.size) ≤ g' ∧
        ((t.size = 0 ∧ Known CODE message 0x33b (0 :: webArgs h r s x y t.size rest)
          (memSize size (challengeAt a.size t.size))
          ((64, wordBytes (w (challengeAt a.size t.size))) :: webData h a t)
          g' state substate rd e) ∨
        (0 < t.size ∧ Known CODE message 0xc0d
          (w y :: w x :: w (structAt a.size t.size) :: 1#256 ::
            w (challengeAt a.size t.size) :: 2384#256 ::
            webRest (challengeAt a.size t.size) h r s x y t.size rest)
          (memSize size (soladyFmp a.size t.size)) (soladyFacts h r s a t)
          g' state substate rd e))) := by
  have hc := webauthn_client_size h t
  intro e hk
  have hm := hk.2.2.1
  let c := challengeAt a.size t.size
  let p := structAt a.size t.size
  have hp := padded_lt a.size
  have hl := le_padded a.size
  have ha : authAt t.size < 2 ^ 32 := by unfold authAt CLIENT_DATA_AT; omega
  have hz : 96 ≤ authAt t.size := by unfold authAt CLIENT_DATA_AT; omega
  have hcb : 96 ≤ c ∧ c + 64 < 2 ^ 32 := by
    unfold c challengeAt passkeyFmp authAt CLIENT_DATA_AT
    omega
  have hf : ∀ q ∈ webData h a t, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ c := by
    simp only [webData, List.forall_mem_cons, List.not_mem_nil, false_imp_iff, imp_true_iff,
      and_true, ByteArray.size_append, size_word, hc]
    unfold c challengeAt passkeyFmp authAt CLIENT_DATA_AT
    omega
  have h1 := growth_add (a := c) (b := p) hm (by unfold p structAt c; omega)
  have h2 := growth_add (a := p) (b := p + 192) hm (by omega)
  unfold WEBAUTHN_START_GAS soladyFmp structAt at hg ⊢
  simp only [p, structAt, c] at h1 h2
  obtain ⟨e₁, run₁, g₁, hg₁, hk₁⟩ :=
    webauthn_indices hfork hn hc (by omega) (by omega) e hk
  have hmono : growth size (challengeAt a.size t.size) ≤
      growth size (challengeAt a.size t.size + 64 + 192) := by omega
  by_cases ht : t.size = 0
  · rw [ite_eq_left ht, ite_eq_left ht] at hk₁
    exact ⟨e₁, run₁, g₁, by omega, .inl ⟨ht, hk₁⟩⟩
  rw [ite_eq_right ht, ite_eq_right ht] at hk₁
  unfold c at hf hcb
  obtain ⟨e₂, run₂, g₂, hg₂, hk₂⟩ := webauthn_challenge hfork hh hcb.1 (by omega) hf
    (by omega) (by omega) e₁ hk₁
  rw [memSize_grow hm (by omega)] at hk₂
  have hf' : ∀ q ∈ (c, word 32 ++ word h) :: webData h a t,
      96 ≤ q.1 ∧ q.1 + q.2.size ≤ c + 64 := by
    rw [List.forall_mem_cons]
    refine ⟨⟨hcb.1, by simp only [ByteArray.size_append, size_word]; omega⟩, ?_⟩
    exact fun q hq => ⟨(hf q hq).1, by have := (hf q hq).2; omega⟩
  unfold c at hf'
  have hm' := le_memSize' size (c + 64)
  unfold c at hm'
  obtain ⟨e₃, run₃, g₃, hg₃, hk₃⟩ := webauthn_struct hfork hr hs (by omega) (by omega)
    hcb.2 (by omega) hf' (by omega) (by omega) e₂ hk₂
  rw [memSize_grow hm (by omega)] at hk₃
  refine ⟨e₃, run₁.trans (run₂.trans run₃), g₃, ?_, .inr ⟨by omega, ?_⟩⟩
  · omega
  · apply hk₃.mono
    simp only [soladyFacts, webData, structAt, soladyFmp, List.mem_cons, List.not_mem_nil]
    intro q hq
    rcases hq with hq | hq | hq | hq | hq | hq
    · exact .inl hq
    · exact .inr (.inr (.inr (.inl hq)))
    · exact .inr (.inr (.inr (.inr (.inl hq))))
    · exact .inr (.inr (.inl hq))
    · exact .inr (.inl hq)
    · contradiction

end P256KeyVerifier
