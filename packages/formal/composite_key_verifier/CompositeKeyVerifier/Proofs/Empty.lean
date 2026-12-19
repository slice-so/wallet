import CompositeKeyVerifier.Proofs.Refusal
import CompositeKeyVerifier.Proofs.Tail

/-!
# A call of `verify` with an empty signature, from the start of the frame

With a valid header, the code computes the digest, reads every member, finds no entry, and returns
the word of refusal, or refuses at the first member that does not parse. It sends no message.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/-- The empty signature has no entry. -/
theorem parseEntries_empty : parseEntries .empty 0 = some [] := by
  rw [parseEntries]
  simp

/-- `accepts` refuses the empty signature. -/
theorem not_accepts_empty {answers : Nat → ByteArray → Bool} {self : Nat} {key : ByteArray}
    {hash : Nat} : ¬accepts answers self key hash .empty := by
  rintro ⟨-, h1, -, members, entries, -, he, hlen, -⟩
  rw [parseEntries_empty] at he
  cases he
  simp at hlen
  omega

theorem empty_refused (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    {key : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash .empty) (hh : hash < 2 ^ 256)
    (hk : key.size < 2 ^ 61) (hgood : HeaderValid key) (hg : 400000 ≤ gas) :
    Spec fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Returned state substate false) := by
  have hkp := padded_lt key.size
  have hsel : beAt message.data 0 32 / 2 ^ 224 = VERIFY_SELECTOR := by
    have h := beAt_div (verifyCalldata key hash .empty) 0 4 28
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
  have hsl : beAt message.data (4 + (128 + padded key.size)) 32 = 0 := by
    have := beAt_sigLength key hash .empty
    rw [sigOffset] at this
    rw [hdata]; simpa using this
  have hcds : message.data.size = 0xa4 + padded key.size + padded 0 := by
    rw [hdata, size_verifyCalldata, sigOffset]; simp [padded]; omega
  refine Triple.seq (entry hfork hv hsel h4 h36 h68 h100 hsl hcds (le_padded _) (le_padded _)
    (by omega) (by decide) (by omega)) ?_
  obtain ⟨h2, h1, hct⟩ := hgood
  have ht := byte_of_load (key := key) (hash := hash) (signature := .empty) (i := 0) (by omega)
  have hc := byte_of_load (key := key) (hash := hash) (signature := .empty) (i := 1) (by omega)
  rw [Nat.add_zero] at ht
  rw [← hdata] at ht hc
  have htb := (byteAtOrZero key 0).toNat_lt
  have hcb := (byteAtOrZero key 1).toNat_lt
  refine Triple.seq (to_head hfork (by omega) h2 (by omega) hct ht hc htb hcb hh
    (by omega)).toG.toHoare ?_
  have hdg := (keccak (beBytes 2 0x1901 ++
    word (keccak (word DOMAIN_TYPEHASH ++ word NAME_HASH ++ word VERSION_HASH ++
      word message.currentTarget.toU256.toNat)).toNat ++
    word (keccak (word APPROVAL_TYPEHASH ++ word hash)).toNat)).isLt
  have hb : HeadBounds 0 0 0 2 (byteAtOrZero key 1).toNat (byteAtOrZero key 0).toNat 0
      (4 + (128 + (padded key.size + 32))) key.size
      (digest message.currentTarget.toU256.toNat hash) :=
    ⟨by omega, by decide, by omega, by decide, by decide, by decide, by decide, hcb, htb, hdg⟩
  refine Triple.consequence ((tail hfork hdata (Nat.le_refl 0) _ 0 2 _ rfl (Nat.zero_le _) h2 hb
    (by omega)).toG.toHoare) (fun _ h => h) fun evm h => ⟨h.1, ?_⟩
  have hne : (0 = (byteAtOrZero key 0).toNat) = False := by simp; omega
  simpa [hne] using h

end CompositeKeyVerifier
