import CompositeKeyVerifier.Proofs.EncodeEnd
import CompositeKeyVerifier.Proofs.AnyEntry

/-!
# The call data of a member's verifier

From the check of the member's length in `_verifies` (`0x51b`) with a member longer than its
20-byte verifier, the code encodes `verify` of the member's key, the digest and the entry's
signature in memory from the free memory pointer `p`, and reaches the GAS before the STATICCALL
(`0x6f8`) with the call's operands on the stack. The run is the four segments of
`Proofs/EncodeHead.lean`, `Proofs/EncodeKey.lean`, `Proofs/EncodeSig.lean` and
`Proofs/EncodeEnd.lean` in a row.

`encode` states the run with a bound on the gas it uses; `encode_any` from any gas, reaching the
GAS or stopping with an error; `encode_spec` with the call data in the terms of `Spec.lean`.
-/

namespace CompositeKeyVerifier.Encode

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The end of the encoding, the new free memory pointer: the call data runs from `p + 32` to it. -/
def encodeEnd (p L N : Nat) : Nat := p + 196 + padded (L - 20) + padded N

/-- The length of the call data. -/
def encodeLen (L N : Nat) : Nat := 164 + padded (L - 20) + padded N

/-- The size of memory after the encoding: its last write, a zero word after the signature, ends
at `p + 228 + padded (L - 20) + N`. -/
def encodeSize (size p L N : Nat) : Nat := memSize size (p + 228 + padded (L - 20) + N)

/-- A bound on the gas of the run from `0x51b` to the GAS before the STATICCALL. -/
def encodeCost (size p L N : Nat) : Nat :=
  1700 + 3 * wordCount (L - 20) + 3 * wordCount N +
    (memoryGasCost (encodeSize size p L N) - memoryGasCost size)

theorem encodeLen_eq (p L N : Nat) : encodeEnd p L N - (p + 32) = encodeLen L N := by
  unfold encodeEnd encodeLen; omega

/-- The call data's length is `encodeLen`. -/
theorem size_encodedCall (data : ByteArray) (m L dg so N : Nat) :
    (encodedCall data m (L - 20) dg so N).size = encodeLen L N := by
  rw [encodedCall, size_verifyCalldata, sigOffset, size_callBytes, size_callBytes, encodeLen]
  omega

/-- The call data ends within memory, memory only grows, and by less than `2 ^ 18` bytes past
`p`. -/
theorem encode_bounds (size p L N : Nat) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16) :
    p ≤ encodeEnd p L N ∧ encodeEnd p L N ≤ p + 2 ^ 18 ∧
      p + 32 + encodeLen L N ≤ encodeSize size p L N ∧ size ≤ encodeSize size p L N ∧
      encodeSize size p L N ≤ max size (p + 2 ^ 18) := by
  have h1 := le_memSize size (p + 228 + padded (L - 20) + N)
  have h2 := le_memSize' size (p + 228 + padded (L - 20) + N)
  have hK : padded (L - 20) < L - 20 + 32 := by unfold padded; omega
  have hN : padded N < N + 32 := by unfold padded; omega
  have hNle : N ≤ padded N := by unfold padded; omega
  have h3 : encodeSize size p L N ≤ max size (p + 2 ^ 18) := by
    unfold encodeSize memSize
    split
    · omega
    · have : ceil32 (p + 228 + padded (L - 20) + N) ≤ p + 228 + padded (L - 20) + N + 31 := by
        unfold ceil32 WORD_BYTES; split <;> omega
      omega
  unfold encodeEnd encodeLen encodeSize
  unfold encodeSize at h3
  refine ⟨by omega, by omega, by omega, h1, h3⟩

/-- From `0x51b` with a member longer than 20 bytes to the GAS before the STATICCALL, using at most
`encodeCost` gas. -/
theorem encode (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L N p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32)
    (hg : encodeCost size p L N ≤ gas) :
    HoareGA fork (Known CODE message 1307
      (verifiesStack N L i s a m dg c t sigLen sd hash keyLen) size [(64, wordBytes (w p))]
      gas state substate rd)
      (fun evm => ∃ g', gas ≤ g' + encodeCost size p L N ∧ Known CODE message 1784
        (w (beAt message.data (m + 134) 20) :: w (p + 32) :: w (encodeLen L N) :: 0 :: 32#256 ::
          callTail p (beAt message.data (m + 134) 20) N L i s a m dg c t sigLen sd hash keyLen)
        (encodeSize size p L N)
        [(p + 32, encodedCall message.data m (L - 20) dg (a + 3 + sd) N),
          (64, wordBytes (w (encodeEnd p L N)))]
        g' state substate rd evm) := by
  intro evm0 hk0
  have hS : size % 32 = 0 := hk0.2.2.1
  -- The sizes and the budget of memory.
  obtain ⟨B, hBdef⟩ : ∃ B, B = encodeSize size p L N := ⟨_, rfl⟩
  have hBmod : B % 32 = 0 := hBdef ▸ memSize_mod hS
  have hSB : size ≤ B := hBdef ▸ le_memSize _ _
  have hEB : p + 228 + padded (L - 20) + N ≤ B := hBdef ▸ le_memSize' _ _
  have hmB := memoryGasCost_mono hSB
  have hKp : L - 20 ≤ padded (L - 20) := by unfold padded; omega
  unfold encodeCost at hg
  rw [← hBdef] at hg
  -- From `0x51b` to the encoder.
  obtain ⟨e1, r1, g1, hg1, hk1⟩ := to_encoder (p := p) hfork hb h20 hLb (by omega) evm0 hk0
  -- The key.
  obtain ⟨e2, r2, S1, g2, e, hk2, hS1, he, hg2⟩ := encode_key hfork (B := B) hb h20 hLb hp hp2 hS
    hSB (by omega) hBmod (by omega) e1 hk1
  have hS1mod : S1 % 32 = 0 := hS1 ▸ memSize_mod hS
  have hS1B : S1 ≤ B := hS1 ▸ memSize_lt hSB (by omega) hBmod
  have hpS1 : p + 196 + (L - 20) ≤ S1 := hS1 ▸ le_memSize' _ _
  have hm1 := memoryGasCost_mono hS1B
  have hm0 := memoryGasCost_mono (hS1 ▸ le_memSize size (p + 196 + (L - 20)))
  -- The signature: the copy of its bytes only when it has some.
  have hsig : ∃ e3, Reaches (StepGA fork) e2 e3 ∧ SigDone message S1 g2 e p
      (beAt message.data (m + 134) 20) N L i s a m dg c t sigLen sd hash keyLen state substate
      rd e3 := by
    rcases Nat.eq_zero_or_pos N with rfl | hN
    · exact encode_sig_empty hfork (B := B) hb h20 hLb hp hp2 he hS1mod hS1B hpS1 (by omega)
        hBmod (by omega) e2 hk2
    · exact encode_sig hfork (B := B) hb h20 hLb hNb hN hp hp2 he hS1mod hS1B hpS1 (by omega)
        hBmod (by omega) e2 hk2
  obtain ⟨e3, r3, S2, g3, q, hk3, hS2, hq, hg3⟩ := hsig
  have hS2B : S2 = B := by
    rw [hS2, hS1, memSize_grow hS (by omega), hBdef, encodeSize]
    congr 1
    omega
  subst hS2B
  have hS2mod : S2 % 32 = 0 := hBmod
  -- The length, the free memory pointer, the selector and the operands.
  obtain ⟨e4, r4, g4, hg4, hk4⟩ := encode_end hfork hb h20 hLb hNb hp hp2 he hq hS2mod
    (by omega) (by omega) e3 hk3
  refine ⟨e4, r1.trans (r2.trans (r3.trans r4)), g4, ?_, ?_⟩
  · unfold encodeCost
    rw [← hBdef]
    omega
  · have hqe : q = encodeEnd p L N := by unfold encodeEnd; omega
    rw [hqe, encodeLen_eq, hBdef] at hk4
    exact hk4

/-- `encode` from any gas: the run reaches the GAS before the STATICCALL with some gas, or stops
with an error. -/
theorem encode_any (hfork : .shapella ≤ fork)
    {i s a m c t sigLen sd hash keyLen dg L N p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32) :
    Hoare fork (KnownAny CODE message 1307
      (verifiesStack N L i s a m dg c t sigLen sd hash keyLen) size [(64, wordBytes (w p))]
      state substate rd)
      (fun evm => KnownAny CODE message 1784
        (w (beAt message.data (m + 134) 20) :: w (p + 32) :: w (encodeLen L N) :: 0 :: 32#256 ::
          callTail p (beAt message.data (m + 134) 20) N L i s a m dg c t sigLen sd hash keyLen)
        (encodeSize size p L N)
        [(p + 32, encodedCall message.data m (L - 20) dg (a + 3 + sd) N),
          (64, wordBytes (w (encodeEnd p L N)))]
        state substate rd evm ∨ Failed evm) :=
  any_of (cost := encodeCost size p L N) (fun _ _ h => KnownAny.of_addGas h)
    fun _ hg => Triple.consequence (encode hfork hb h20 hLb hNb hp hp2 hg) (fun _ h => h)
      fun _ ⟨g', _, h⟩ => ⟨g', h⟩

/-- The call data in the terms of `Spec.lean`: `verify` of the member's key from its 21st byte,
the digest, and the entry's signature, when the call data is `verifyCalldata key hash signature`
and the signature's bytes start at `sd`. -/
theorem encodedCall_spec {key signature : ByteArray} {hash m L dg a sd N : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    (hsd : sd = 4 + sigOffset key + 32) (h20 : 20 ≤ L)
    (hk : m + 2 + L ≤ key.size) (hs : a + 3 + N ≤ signature.size) :
    encodedCall message.data m (L - 20) dg (a + 3 + sd) N =
      verifyCalldata (slice (slice key (m + 2) (m + 2 + L)) 20 L) dg
        (slice signature (a + 3) (a + 3 + N)) := by
  have hsz := size_verifyCalldata key hash signature
  have hpk : key.size ≤ padded key.size := by unfold padded; omega
  have hps : signature.size ≤ padded signature.size := by unfold padded; omega
  unfold sigOffset at hsd hsz
  unfold encodedCall callBytes
  rw [bufferRead_slice (by rw [hdata]; omega), bufferRead_slice (by rw [hdata]; omega), hdata,
    slice_key_part (by omega) hk,
    show a + 3 + sd = a + 3 + (4 + sigOffset key + 32) by rw [hsd, sigOffset],
    slice_sig_part hs]

/-- `encode` with the call data in the terms of `Spec.lean`. -/
theorem encode_spec (hfork : .shapella ≤ fork) {key signature : ByteArray}
    {gas i s a m c t sigLen sd hash keyLen dg L N p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32)
    (hdata : message.data = verifyCalldata key hash signature)
    (hsd : sd = 4 + sigOffset key + 32)
    (hk : m + 2 + L ≤ key.size) (hs : a + 3 + N ≤ signature.size)
    (hg : encodeCost size p L N ≤ gas) :
    HoareGA fork (Known CODE message 1307
      (verifiesStack N L i s a m dg c t sigLen sd hash keyLen) size [(64, wordBytes (w p))]
      gas state substate rd)
      (fun evm => ∃ g', gas ≤ g' + encodeCost size p L N ∧ Known CODE message 1784
        (w (beAt message.data (m + 134) 20) :: w (p + 32) :: w (encodeLen L N) :: 0 :: 32#256 ::
          callTail p (beAt message.data (m + 134) 20) N L i s a m dg c t sigLen sd hash keyLen)
        (encodeSize size p L N)
        [(p + 32, verifyCalldata (slice (slice key (m + 2) (m + 2 + L)) 20 L) dg
            (slice signature (a + 3) (a + 3 + N))),
          (64, wordBytes (w (encodeEnd p L N)))]
        g' state substate rd evm) := by
  rw [← encodedCall_spec hdata hsd (by omega) hk hs]
  exact encode hfork hb h20 hLb hNb hp hp2 hg

end CompositeKeyVerifier.Encode
