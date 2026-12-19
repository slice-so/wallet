import CompositeKeyVerifier.Proofs.EncodeKey

/-!
# The digest, the signature's offset and the signature

After the key, the encoder writes the digest at `p + 68`, the offset of the signature at
`p + 100`, then the entry's signature as `bytes` from the end `e` of the key's encoding: its
length `N`, its bytes copied from the call data (none when `N = 0`), and a word of zeros after
them, of which the bytes up to the next multiple of 32 are the padding.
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

/-- The facts after the signature, above `keyFacts`. -/
def sigFacts (data : ByteArray) (p e N so dg K m : Nat) : List (Nat × ByteArray) :=
  (e + 32 + N, zeros (padded N - N)) :: (e + 32, ⟨(bufferRead data so N).toArray⟩) ::
    (e, wordBytes (w N)) :: (p + 100, wordBytes (w (128 + padded K))) ::
    (p + 68, wordBytes (w dg)) :: keyFacts data p K m

/-- The frame after the signature: the end `q` of the encoding on the stack, the size `S'` that
memory grew to, and at most `400 + 3 * wordCount N` gas spent besides the growth. -/
def SigDone (message : Message fork) (S g e p v N L i s a m dg c t sigLen sd hash keyLen : Nat)
    (state : State.TransactionState) (substate : Substate) (rd : ByteArray)
    (evm : Evm fork Nat) : Prop :=
  ∃ S' g' q, Known CODE message 1465 (w q :: belowStack v N L i s a m dg c t sigLen sd hash keyLen)
      S' (sigFacts message.data p e N (a + 3 + sd) dg (L - 20) m) g' state substate rd evm ∧
    S' = memSize S (e + 64 + N) ∧ q = e + 32 + padded N ∧
    g + memoryGasCost S ≤ g' + memoryGasCost S' + 400 + 3 * wordCount N

theorem known_empty {code : ByteArray} {message : Message fork} {pc : Nat} {stack : List U256}
    {size : Nat} {facts : List (Nat × ByteArray)} {gas : Nat} {evm : Evm fork Nat}
    {data : ByteArray} {o x : Nat} (hx : x ≤ size)
    (h : Known code message pc stack size facts gas state substate rd evm) :
    Known code message pc stack size ((x, ⟨(bufferRead data o 0).toArray⟩) :: facts) gas state
      substate rd evm := by
  refine ⟨h.1, h.2.1, h.2.2.1, fun f hf => ?_⟩
  rcases List.mem_cons.mp hf with rfl | hf
  · have hs := size_bufferRead data o 0
    refine ⟨by rw [hs, h.2.1]; omega, ?_⟩
    rw [hs]
    apply EthLib.Base.eq_of_byteAtOrZero (by rw [hs]; rfl)
    intro i
    simp [memoryReadBytes, EthLib.Base.byteAtOrZero, hs]
  · exact h.2.2.2 f hf

/- About 40 steps, each normalized by `simp`, with the memory's growth named at each write: past
the default budget. -/
set_option maxHeartbeats 4000000 in
/-- The digest, the signature's offset and a signature of some bytes. -/
theorem encode_sig (hfork : .shapella ≤ fork)
    {g i s a m c t sigLen sd hash keyLen dg L N p S v B e : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16) (hN : 0 < N)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32) (he : e = p + 164 + padded (L - 20))
    (hS : S % 32 = 0) (hSB : S ≤ B) (hpS : p + 196 + (L - 20) ≤ S)
    (hEB : e + 64 + N ≤ B) (hB : B % 32 = 0)
    (hg : 400 + 3 * wordCount N + memoryGasCost B ≤ g + memoryGasCost S) :
    HoareGA fork (Known CODE message 2515
      (keyStack e p v N L i s a m dg c t sigLen sd hash keyLen)
      S (keyFacts message.data p (L - 20) m) g state substate rd)
      (SigDone message S g e p v N L i s a m dg c t sigLen sd hash keyLen state substate rd) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have he' := he
  unfold padded at he'
  unfold keyStack belowStack headStack keyFacts
  have hmB := memoryGasCost_mono hSB
  euntil 1465 B [and_not31]
  refine Triple.of_imp fun evm h => ?_
  have hz := h.read (List.mem_cons_self) (offset := 0) (length := padded N - N)
    (by rw [size_wordBytes]; unfold padded; omega)
  rw [wordBytes_zero, read_zeros (by unfold padded; omega),
    show e + (N + 32) + 0 = e + 32 + N by omega,
    show e - (p + 36) = 128 + padded (L - 20) by unfold padded; omega,
    show p + (164 + (L - 20)) = p + 164 + (L - 20) by omega] at hz
  simp (disch := omega) only [add_w, and_w, and_not31] at hz
  unfold SigDone sigFacts keyFacts belowStack headStack
  simp only [Nat.add_assoc] at hz ⊢
  refine ⟨_, _, _, hz.mono ?_, ?_, ?_, by omega⟩
  · simp
  · subst_vars
    simp (disch := omega) only [memSize_grow]
    congr 1
    omega
  · unfold padded; omega

/- About 40 steps, each normalized by `simp`, with the memory's growth named at each write: past
the default budget. -/
set_option maxHeartbeats 4000000 in
/-- The digest, the signature's offset and a signature of no bytes. -/
theorem encode_sig_empty (hfork : .shapella ≤ fork)
    {g i s a m c t sigLen sd hash keyLen dg L p S v B e : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32) (he : e = p + 164 + padded (L - 20))
    (hS : S % 32 = 0) (hSB : S ≤ B) (hpS : p + 196 + (L - 20) ≤ S)
    (hEB : e + 64 ≤ B) (hB : B % 32 = 0)
    (hg : 400 + memoryGasCost B ≤ g + memoryGasCost S) :
    HoareGA fork (Known CODE message 2515
      (keyStack e p v 0 L i s a m dg c t sigLen sd hash keyLen)
      S (keyFacts message.data p (L - 20) m) g state substate rd)
      (SigDone message S g e p v 0 L i s a m dg c t sigLen sd hash keyLen state substate rd) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have he' := he
  unfold padded at he'
  unfold keyStack belowStack headStack keyFacts
  have hmB := memoryGasCost_mono hSB
  euntil 1465 B [and_not31]
  refine Triple.of_imp fun evm h => ?_
  have hz := h.read (List.mem_cons_self) (offset := 0) (length := 0) (by rw [size_wordBytes]; omega)
  rw [wordBytes_zero, read_zeros (by omega)] at hz
  have hz' := known_empty (data := message.data) (o := a + 3 + sd) (x := e + 32) (by omega) hz
  rw [show e - (p + 36) = 128 + padded (L - 20) by unfold padded; omega,
    show p + (164 + (L - 20)) = p + 164 + (L - 20) by omega] at hz'
  simp (disch := omega) only [add_w, and_w, and_not31] at hz'
  unfold SigDone sigFacts keyFacts belowStack headStack
  simp only [Nat.add_assoc, Nat.add_zero, show padded 0 = 0 from rfl] at hz' ⊢
  refine ⟨_, _, _, hz'.mono ?_, ?_, ?_, by omega⟩
  · simp
  · subst_vars
    simp (disch := omega) only [memSize_grow]
  · omega


end CompositeKeyVerifier.Encode
