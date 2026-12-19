import P256KeyVerifier.Proofs.Base64Start
import P256KeyVerifier.Proofs.Base64Finish
import P256KeyVerifier.Proofs.Shapes

/-!
# Base64url encoding of a 32-byte challenge

At 0x4db the encoder receives a 32-byte string and both flags set. It returns an unpadded
43-byte string and restores the word after the challenge, even when that word overlaps
other named data.
-/

namespace P256KeyVerifier

open BytecodeLogic
open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray} {pc size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}


open EthLib.Execution.State (TransactionState)
open Base64

/-- Setup, eleven iterations, and the restore and return, excluding memory growth. -/
def BASE64_GAS : Nat := 145 + 11 * 159 + 133

private theorem challenge_length (h : Nat) : (word h).data.toList.length = 32 := by
  rw [Array.length_toList, ByteArray.size_data, size_word]

private theorem encoded_length (h : Nat) : (base64url (word h)).size = 43 :=
  output_size (l := (word h).data.toList) (n := 10) (by rw [challenge_length])

-- The saved memory and the suffix induction use different lists of known ranges.
set_option maxHeartbeats 800000 in
private theorem encode {h f d : Nat} {x : U256} (hfork : .fusaka ≤ fork)
    (hr : rest.length + 14 ≤ 1024) (hd : 96 ≤ d) (hdf : d + 64 ≤ f)
    (hf : f + 108 < 2 ^ 32) (hs : d + 96 ≤ size)
    (ha : ∀ q ∈ facts, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ f)
    (hb : (d, word 32 ++ word h) ∈ facts)
    (hg : 1763 + growth size (f + 104) ≤ g) :
    HoareGA fork (Known CODE message 0x553 (x :: (beforeLoad f d rest).tail) size
        ((d + 64, wordBytes x) :: (31, BASE64URL) :: facts) g state substate rd)
      (Known CODE message 0x59b (ending f d rest) (memSize size (f + 104))
        ((f + 32, base64url (word h)) :: facts)
        (g - (1763 + growth size (f + 104))) state substate rd) := by
  intro e hk
  let saved := savedBytes e.memory 96 f (d + 64)
  have hc : Holds e.memory (d + 64) (wordBytes x) := hk.2.2.2 _ List.mem_cons_self
  have ht : Holds e.memory 31 BASE64URL := hk.2.2.2 _ (by right; left)
  have hall : HoldsAll e.memory facts := fun q hq => hk.2.2.2 _ (by right; right; exact hq)
  have hw : Holds e.memory d (word 32 ++ word h) := hall _ hb
  have hw' := hw.right
  rw [size_word] at hw'
  obtain ⟨mid, hr₁, hm⟩ := Base64.zero (facts := saved) (h := h) (f := f) (x := x)
    (g := g) hfork hr hd (by omega) hs (by omega) (fun q hq => (saved_bounds hq).2.2)
    e ⟨hk.1, hk.2.1, hk.2.2.1, by
      intro q hq
      simp only [List.mem_cons] at hq
      rcases hq with rfl | rfl | hq
      · exact hw'
      · exact ht
      · exact saved_holds _ _ _ _ _ hq⟩
  have hlen := challenge_length h
  obtain ⟨last, hr₂, hl⟩ := Base64.loop (n := 10) (stop := d + 33) (p := f + 32)
    (endPtr := f + 76) (d := d) (l := (word h).data.toList) (a := d + 64) (f := f)
    (x := x) (facts := (31, BASE64URL) :: saved) (g := g - 8) (size := size)
    hfork hr (by omega) (by omega) (by omega) (by omega) (by omega) (by omega)
    (by omega) List.mem_cons_self (by
      intro q hq
      rcases List.mem_cons.mp hq with rfl | hq
      · change 4 ≤ 31 ∧ 31 + 64 ≤ f + 32; omega
      · have := saved_bounds hq; omega)
    (by rw [show f + 76 + 28 = f + 104 by omega]; omega) mid hm
  rw [show f + 76 + 28 = f + 104 by omega] at hl
  have hs' := le_memSize' size (f + 104)
  obtain ⟨after, hr₃, ho⟩ := Base64.restore (M := e.memory) (x := x)
    (b := base64url (word h)) (g := g - 8 - (1749 + growth size (f + 104)))
    hdf hf hs' (by omega) last (Known.weaken_facts hl (by
      intro q hq
      rcases List.mem_cons.mp hq with rfl | hq
      · left
      · right; right; exact hq))
  have hc' : Holds after.memory (d + 64) (wordBytes x) := ho.2.2.2 _ List.mem_cons_self
  have hsaved : HoldsAll after.memory saved := fun q hq =>
    ho.2.2.2 q (by right; right; exact hq)
  rw [show g - 8 - (1749 + growth size (f + 104)) - 6 =
    g - (1763 + growth size (f + 104)) by omega] at ho
  refine ⟨after, hr₁.trans (hr₂.trans hr₃), ho.1, ho.2.1, ho.2.2.1, ?_⟩
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact ho.2.2.2 _ (by right; left)
  · exact restore_saved hc hc' hsaved (by rw [ho.2.1]; omega) (hall q hq)
      (ha q hq).1 (ha q hq).2

-- Composing the three growth charges keeps several dependent frame sizes in scope.
set_option maxHeartbeats 800000 in
/-- Solady's Base64 encoder with both flags set returns the 43 unpadded characters at
the old free pointer. The pointer advances by 108 while the final store ends at 107. -/
theorem base64_block (hfork : .fusaka ≤ fork) {h data f ret size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hh : h < 2 ^ 256) (hret : ret = 0x267 ∨ ret = 0xc1c ∨ ret = 0x68b)
    (hf : f + 108 < 2 ^ 32) (hfacts : Below f facts) (hdata : (data, word 32 ++ word h) ∈ facts)
    (hroom : rest.length + 15 ≤ 1024)
    (hptr : (64, wordBytes (w f)) ∉ facts.erase (64, wordBytes (w f)))
    (hg : BASE64_GAS + growth size (f + 107) ≤ g) :
    HoareGA fork
      (Known CODE message 0x4db (1#256 :: 1#256 :: w data :: w ret :: rest) size facts g state
        substate rd)
      (fun evm => ∃ g', g - BASE64_GAS - growth size (f + 107) ≤ g' ∧
        Known CODE message ret (w f :: rest) (memSize size (f + 107))
          ((64, wordBytes (w (f + 108))) :: (f, word 43 ++ base64url (word h)) ::
            facts.erase (64, wordBytes (w f)))
          g' state substate rd evm) := by
  intro e hk
  let fs := facts.erase (64, wordBytes (w f))
  have ha : ∀ q ∈ fs, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ f := by
    intro q hq
    rcases hfacts.2 q (List.mem_of_mem_erase hq) with rfl | hb
    · exact (hptr hq).elim
    · exact hb
  have hne : (data, word 32 ++ word h) ≠ (64, wordBytes (w f)) := by
    intro he
    have := congrArg (fun q : Nat × ByteArray => q.2.size) he
    simp only [ByteArray.size_append, size_word, size_wordBytes] at this
    omega
  have hb : (data, word 32 ++ word h) ∈ fs := (List.mem_erase_of_ne hne).mpr hdata
  have hd := ha _ hb
  simp only [ByteArray.size_append, size_word] at hd
  have hw : Holds e.memory data (word 32 ++ word h) := hk.2.2.2 _ hdata
  have hs := hw.1
  rw [hk.2.1, ByteArray.size_append, size_word, ← wordBytes_w hh, size_wordBytes] at hs
  have hlen : Holds e.memory data (wordBytes (w 32)) := by
    rw [wordBytes_w (by decide)]
    exact hw.left
  have hr : (w ret :: rest).length + 14 ≤ 1024 := by simp only [List.length_cons]; omega
  have hm := hk.2.2.1
  have h₁ := growth_pair (a := data + 96) (b := f + 104) hm (by omega)
  have h₂ := growth_pair (a := f + 104) (b := f + 107) hm (by omega)
  unfold BASE64_GAS at hg ⊢
  obtain ⟨mid, hr₁, hm₁⟩ := Base64.start (f := f) (d := data) (g := g)
    (facts := fs) (size := size) hfork hr (by omega) (by omega) (fun q hq => (ha q hq).1)
    (by omega) e ⟨hk.1, hk.2.1, hm, by
      intro q hq
      simp only [List.mem_cons] at hq
      rcases hq with rfl | rfl | hq
      · exact hlen
      · exact hk.2.2.2 _ hfacts.1
      · exact hk.2.2.2 q (List.mem_of_mem_erase hq)⟩
  obtain ⟨loaded, hr₂, x, hm₂⟩ := mload_unnamedGA (pc := 0x552) (code := CODE)
    (p := data + 64) (rest := (beforeLoad f data (w ret :: rest)).tail) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [show data + 64 + 32 = data + 96 by omega]; omega) mid hm₁
  rw [show data + 64 + 32 = data + 96 by omega] at hm₂
  obtain ⟨done, hr₃, hm₃⟩ := encode (f := f) (x := x)
    (g := g - 134 - (3 + growth size (data + 96))) hfork hr hd.1 hd.2 hf
    (le_memSize' size (data + 96)) ha hb (by omega) loaded hm₂
  rw [memSize_grow hm (by omega)] at hm₃
  have hg' : 127 + growth (memSize size (f + 104)) (f + 107) ≤
      g - 134 - (3 + growth size (data + 96)) -
        (1763 + growth (memSize size (data + 96)) (f + 104)) := by omega
  obtain ⟨after, hr₄, hm₄⟩ := Base64.finish (d := data) hfork hroom hret hf (by omega)
    (le_memSize' size (f + 104)) (encoded_length h) ha hg' done hm₃
  rw [memSize_grow hm (by omega)] at hm₄
  exact ⟨after, hr₁.trans (hr₂.trans (hr₃.trans hr₄)), _, by omega, hm₄⟩

end P256KeyVerifier
