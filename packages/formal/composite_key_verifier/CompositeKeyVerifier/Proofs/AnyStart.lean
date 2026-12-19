import CompositeKeyVerifier.Proofs.AnyEntry
import BytecodeLogic.Safe

/-!
# From the start of a call of `verify` to the loop, at any gas

From the start frame of a message with the call data of `verify(key, hash, signature)` and no
value, with any gas, the code reaches the return of refusal when the key's header is malformed,
the head of the loop of `_verify` with the digest when it is valid (`LoopStart`), or stops with an
error (`before_loop`). `before_loop_safe` states the same of the runs that end with no error.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/-- The frame at the head of the loop of `_verify` before its first member, with any gas: the
first member at byte 2 of the key, no entry read, nothing signed, the digest of the account that
runs the code, the free memory pointer at `0x1e2`, and no return data. -/
def LoopStart (message : Message fork) (key signature : ByteArray) (hash : Nat)
    (state : State.TransactionState) (substate : Substate) (evm : Evm fork Nat) : Prop :=
  KnownAny CODE message 688
    (headStack 0 0 0 2 (digest message.currentTarget.toU256.toNat hash)
      (byteAtOrZero key 1).toNat (byteAtOrZero key 0).toNat signature.size
      (4 + (128 + (padded key.size + 32))) hash key.size)
    512 [(64, wordBytes 482#256)] state substate .empty evm

/-- From the start of a call of `verify(key, hash, signature)` with any gas: the return of refusal
when the header is malformed, the head of the loop when it is valid, or an error. -/
theorem before_loop (hfork : .shapella ≤ fork) (hv : message.value = 0)
    {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature) (hh : hash < 2 ^ 256)
    (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61) :
    Hoare fork (KnownAny CODE message 0 [] 0 [] state substate .empty)
      (fun evm => ((¬HeaderValid key ∧ Returned state substate false evm) ∨
        (HeaderValid key ∧ LoopStart message key signature hash state substate evm)) ∨
        Failed evm) := by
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
  -- The dispatcher and the decoder, at any gas.
  have hentry := any_of (state := state) (substate := substate) (cost := 1000)
    (R := KnownAny CODE message 219 [w signature.size, w (4 + (128 + (padded key.size + 32))),
      w hash, w key.size, w 132, 131#256, 0, w signature.size,
      w (4 + (128 + (padded key.size + 32))), w hash, w key.size, w 132, 64#256, w 38458136]
      96 [(64, wordBytes 128#256)] state substate .empty)
    (fun _ _ h => KnownAny.of_addGas h)
    (fun g hg => Triple.consequence (entryGA hfork hv hsel h4 h36 h68 h100 hsl hcds (le_padded _)
      (le_padded _) (by omega) (by omega) hg) (fun _ h => h) fun _ h => ⟨_, h⟩)
  refine Hoare.any_seq hentry ?_
  have htb := (byteAtOrZero key 0).toNat_lt
  have hcb := (byteAtOrZero key 1).toNat_lt
  have ht' := div248_lt message.data 132
  have hc' := div248_lt message.data 133
  by_cases hgood : HeaderValid key
  · obtain ⟨h2, h1, hct⟩ := hgood
    have ht := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 0)
      (by omega)
    have hc := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 1)
      (by omega)
    rw [Nat.add_zero] at ht
    rw [← hdata] at ht hc
    refine Triple.consequence (any_of (cost := 805)
      (R := LoopStart message key signature hash state substate) (fun _ _ h => KnownAny.of_addGas h)
      (fun g hg => Triple.consequence (to_head hfork (by omega) h2 (by omega) hct ht hc htb hcb hh
        hg) (fun _ h => h) fun _ h => ⟨_, h⟩)) (fun _ h => h) ?_
    rintro evm (h | h)
    · exact .inl (.inr ⟨⟨h2, h1, hct⟩, h⟩)
    · exact .inr h
  · refine Triple.consequence (any_of (cost := 1000) (R := Returned state substate false)
      (fun _ _ h => Returned.of_addGas h)
      (fun g hg => header_refusesGA (keyLen := key.size) (sigLen := signature.size)
        (sd := 4 + (128 + (padded key.size + 32))) (hash := hash) hfork (by omega) ?_ rfl rfl ht'
        hc' hg)) (fun _ h => h) ?_
    · -- The header that the code reads is the key's.
      by_cases h2 : 2 ≤ key.size
      · right
        have ht := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 0)
          (by omega)
        have hc := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 1)
          (by omega)
        rw [Nat.add_zero] at ht
        rw [show 132 + 1 = 133 by rfl] at hc
        rw [hdata, ht, hc]
        unfold HeaderValid at hgood
        omega
      · left; omega
    · rintro evm (h | h)
      · exact .inl (.inl ⟨hgood, h⟩)
      · exact .inr h

/-- `before_loop` for the runs that end with no error: from the start, a run ends in `Q` when the
return of refusal of a malformed header is in `Q` and every run from the head of the loop with a
valid header that ends with no error ends in `Q`. -/
theorem before_loop_safe (hfork : .shapella ≤ fork) (hv : message.value = 0)
    {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature) (hh : hash < 2 ^ 256)
    (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61)
    {bound : Nat} {runChild : MessageRunner fork Nat bound} {Q : Evm fork Nat → Prop}
    (hrefuse : ¬HeaderValid key → ∀ evm, Returned state substate false evm → Q evm)
    (hloop : HeaderValid key → ∀ evm, LoopStart message key signature hash state substate evm →
      Safe bound runChild Q evm)
    {evm : Evm fork Nat} (hstart : KnownAny CODE message 0 [] 0 [] state substate .empty evm) :
    Safe bound runChild Q evm := by
  refine Safe.of_hoare (before_loop hfork hv hdata hh hk hs) (fun after h => ?_) hstart
  rcases h with (⟨hbad, hr⟩ | ⟨hgood, hl⟩) | hf
  · exact Safe.of_stopped hr.1 fun _ => hrefuse hbad after hr
  · exact hloop hgood after hl
  · exact Safe.of_failed hf

end CompositeKeyVerifier
