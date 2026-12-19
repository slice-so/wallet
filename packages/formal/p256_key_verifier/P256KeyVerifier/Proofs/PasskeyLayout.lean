import P256KeyVerifier.Proofs.WebauthnData
import P256KeyVerifier.Proofs.PasskeySlices
import P256KeyVerifier.Proofs.PasskeyReads
import P256KeyVerifier.Proofs.PasskeyAuth
import P256KeyVerifier.Proofs.WebauthnIndices

/-!
# The passkey layout after Base64

The two strings and the tail form the client data. The authenticator follows in memory.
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

/-- Both slices, packed copies, variable copies and scalar reads. -/
def PASSKEY_LAYOUT_GAS (l t : Nat) : Nat :=
  SELECT_GAS + PACKED_GAS + TAIL_GAS t + SELECT_GAS + AUTH_GAS l + SCALAR_GAS

/-- The clearing store ends one word beyond the authenticator payload. -/
def passkeyEnd (l t : Nat) : Nat := authAt t + 32 + l + 32

/-- Stack retained below WebAuthnValidation.verify. -/
def passkeyReturn (endAt y x n off h kL kO : Nat) : List U256 :=
  w CLIENT_DATA_AT :: w endAt :: 0 :: w y :: w x :: w n :: w off :: w h :: 164#256 ::
    localsStack 1 y x n off h kL kO

/-- The prefix and challenge fit below the first Base64 allocation. -/
theorem passkey_prefix_below (h : Nat) : Below 288 (prefixFacts h) := by
  refine ⟨List.mem_cons_self, ?_⟩
  simp only [prefixFacts, List.forall_mem_cons, List.not_mem_nil, false_imp_iff, imp_true_iff,
    and_true, ByteArray.size_append, size_word, show CLIENT_DATA_PREFIX.size = 36 by decide]
  exact ⟨.inl trivial, .inr (by decide), .inr (by decide)⟩

/-- The output facts of Base64 retain both strings used by the packed encoder. -/
theorem passkey_packed_inputs (h : Nat) :
    ∀ q ∈ packedInputs (base64url (word h)), q ∈
      (64, wordBytes (w 396)) :: (288, word 43 ++ base64url (word h)) ::
        (prefixFacts h).erase (64, wordBytes (w 288)) := by
  simp [prefixFacts, packedInputs]

/-- The clearing store and memory rounding can both extend the allocation. -/
theorem passkey_memory_bound {size l t : Nat} (hs : size ≤ passkeyFmp l t + 63) :
    memSize size (passkeyEnd l t) ≤ passkeyFmp l t + 63 := by
  apply memSize_le hs
  have := le_padded l
  unfold passkeyEnd passkeyFmp
  omega

-- The six frames share slice equalities and three memory expansion charges.
set_option maxHeartbeats 1800000 in
/-- From Base64's return to the call of WebAuthnValidation.verify, including empty slices. -/
theorem passkey_layout (hfork : .fusaka ≤ fork) {size g off n h y x kL kO : Nat}
    {state : TransactionState} {substate : Substate} {rd sig a t : ByteArray}
    {endAt : Nat} {fs : List (Nat × ByteArray)}
    (hl : n < 2 ^ 61) (ho : off < 2 ^ 64) (hd : off + n ≤ message.data.size)
    (hsig : slice message.data off (off + n) = sig) (hend : endAt = 66 + beAt sig 64 2)
    (hfit : endAt ≤ n) (ha : slice sig 66 endAt = a) (ht : slice sig endAt sig.size = t)
    (hn : a.size + t.size < 2 ^ 31)
    (hf : ∀ q ∈ packedInputs (base64url (word h)), q ∈ fs)
    (hg : PASSKEY_LAYOUT_GAS a.size t.size + growth size (passkeyEnd a.size t.size) ≤ g) :
    HoareGA fork
      (Known CODE message 0x267 (w 288 :: passkeyRest endAt y x n off h kL kO)
        size fs g state substate rd)
      (fun e => ∃ g', g - PASSKEY_LAYOUT_GAS a.size t.size -
          growth size (passkeyEnd a.size t.size) ≤ g' ∧
        Known CODE message 0x5e8
          (webArgs h (beAt sig 0 32) (beAt sig 32 32) x y t.size
            (passkeyReturn endAt y x n off h kL kO))
          (memSize size (passkeyEnd a.size t.size)) (passkeyFacts h a t) g' state substate
          rd e) := by
  intro e hk
  have hm := hk.2.2.1
  have hlen : sig.size = n := by rw [← hsig, slice, ByteArray.size_extract]; omega
  have hal : a.size = endAt - 66 := by rw [← ha, slice, ByteArray.size_extract]; omega
  have htl : t.size = n - endAt := by rw [← ht, slice, ByteArray.size_extract]; omega
  have hta : slice message.data (off + endAt) (off + endAt + t.size) = t := by
    rw [← ht, ← hsig]
    simp only [slice, ByteArray.extract_extract, ByteArray.size_extract]
    congr 1
    omega
  have haa : slice message.data (off + 66) (off + 66 + a.size) = a := by
    rw [← ha, ← hsig]
    simp only [slice, ByteArray.extract_extract, ByteArray.size_extract]
    congr 1
    omega
  have hb := webauthn_encoded_size h
  have hc := webauthn_client_size h t
  have h539 : authAt t.size + 32 = 539 + t.size := by unfold authAt CLIENT_DATA_AT; omega
  have h1 := growth_add (a := 539) (b := 539 + t.size) hm (by omega)
  have h2 := growth_add (a := 539 + t.size) (b := passkeyEnd a.size t.size) hm
    (by unfold passkeyEnd; omega)
  unfold PASSKEY_LAYOUT_GAS at hg ⊢
  have hk' := hk.mono hf
  unfold passkeyRest at hk'
  obtain ⟨e₁, r₁, g₁, hg₁, hk₁⟩ := passkey_select_tail hfork hfit hl
    (by simp [localsStack, argsStack]) (by omega) e hk'
  rw [← htl] at hk₁
  obtain ⟨e₂, r₂, g₂, hg₂, hk₂⟩ := passkey_packed hfork hb
    (by simp [localsStack, argsStack]) (by omega) e₁ hk₁
  have hm₂ := le_memSize' size 539
  obtain ⟨e₃, r₃, g₃, hg₃, hk₃⟩ := passkey_tail hfork hb (by omega) (by omega)
    (by omega) hta (by omega) (by simp [localsStack, argsStack]) (by omega) e₂ hk₂
  rw [memSize_grow hm (by omega)] at hk₃
  obtain ⟨e₄, r₄, g₄, hg₄, hk₄⟩ := passkey_select_auth hfork (by omega) hfit hl
    (by simp [localsStack, argsStack]) (by omega) e₃ hk₃
  rw [← hal] at hk₄
  have hm₄ := le_memSize' size (539 + t.size)
  unfold passkeyEnd at h2 hg ⊢
  obtain ⟨e₅, r₅, g₅, hg₅, hk₅⟩ := passkey_auth hfork hc hn (by omega) (by omega)
    haa (by omega) (by simp [localsStack, argsStack]) (by omega) e₄ hk₄
  rw [memSize_grow hm (by omega), hal] at hk₅
  obtain ⟨e₆, r₆, g₆, hg₆, hk₆⟩ := passkey_scalars hfork (by omega) hl ho hsig
    (by simp [localsStack, argsStack]) (by omega) e₅ hk₅
  rw [← hal] at hk₆
  exact ⟨e₆, r₁.trans (r₂.trans (r₃.trans (r₄.trans (r₅.trans r₆)))),
    g₆, by omega, hk₆⟩

end P256KeyVerifier
