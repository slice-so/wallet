import BytecodeLogic.Calldata
import CompositeKeyVerifier.Proofs.Entry
import CompositeKeyVerifier.Proofs.Header
import BytecodeLogic.ByteStrings

/-!
# A call of `verify` with a malformed key header, from the start of the frame

The call data is the ABI encoding of `verify(key, hash, signature)` (`verifyCalldata`); the words
that the entry and `_verify`'s header read come from `bytecode_logic`'s
`BytecodeLogic/Calldata.lean`.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/-- The header of a key that `_verify` accepts: two bytes at least, and a threshold (the first)
from `1` up to the count (the second). -/
def HeaderValid (key : ByteArray) : Prop :=
  2 ≤ key.size ∧ 1 ≤ (byteAtOrZero key 0).toNat ∧
    (byteAtOrZero key 0).toNat ≤ (byteAtOrZero key 1).toNat

/-- `accepts` needs a valid header. -/
theorem headerValid_of_accepts {answers : Nat → ByteArray → Bool} {self : Nat} {key : ByteArray}
    {hash : Nat} {signature : ByteArray} (h : accepts answers self key hash signature) :
    HeaderValid key :=
  ⟨h.1, h.2.1, h.2.2.1⟩

theorem refuses (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature) (hh : hash < 2 ^ 256)
    (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61) (hbad : ¬HeaderValid key)
    (hg : 1700 ≤ gas) :
    Spec fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (fun evm => evm.running = false ∧ evm.error = none ∧ evm.output = resultWord false ∧
        evm.state = state ∧ evm.substate = substate) := by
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
  refine Triple.seq (entry hfork hv hsel h4 h36 h68 h100 hsl hcds (le_padded _) (le_padded _)
    (by omega) (by omega) (by omega)) ?_
  refine header_refuses hfork (by omega) ?_ rfl rfl (div248_lt _ _) (div248_lt _ _) (by omega)
  -- The header that the code reads is the key's.
  by_cases h2 : 2 ≤ key.size
  · right
    have ht := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 0) (by omega)
    have hc := byte_of_load (key := key) (hash := hash) (signature := signature) (i := 1) (by omega)
    rw [Nat.add_zero] at ht
    rw [hdata, ht, show 132 + 1 = 133 by rfl] at *
    rw [hc]
    unfold HeaderValid at hbad
    omega
  · left; omega

end CompositeKeyVerifier
