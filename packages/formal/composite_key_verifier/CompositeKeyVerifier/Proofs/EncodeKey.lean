import CompositeKeyVerifier.Proofs.EncodeHead

/-!
# The encoder's head word and the key

From the encoder (`0x9c0`) with the free memory pointer `p`: the code writes the offset `0x60`
of the key at `p + 36`, then the key as `bytes` from `p + 132`: its length `K = L - 20`, its bytes
copied from the call data, and a word of zeros after them, of which the bytes up to the next
multiple of 32 are the padding.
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

/-- The facts after the key: its padding, its bytes, its length, the offset `0x60` and the free
memory pointer. -/
def keyFacts (data : ByteArray) (p K m : Nat) : List (Nat × ByteArray) :=
  [(p + 164 + K, zeros (padded K - K)), (p + 164, ⟨(bufferRead data (m + 154) K).toArray⟩),
    (p + 132, wordBytes (w K)), (p + 36, wordBytes 96#256), (64, wordBytes (w p))]

/-- The stack after the key: the end of the key's encoding `e`, then the encoder's operands. -/
def keyStack (e p v N L i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  w e :: 0 :: w (p + 36) :: w N :: w (a + 3 + sd) :: w dg :: w (L - 20) :: w (m + 154) ::
    1465#256 :: belowStack v N L i s a m dg c t sigLen sd hash keyLen

/-- The frame after the key, with the size `S'` that memory grew to and at most
`500 + 3 * wordCount (L - 20)` gas spent besides the growth. -/
def KeyDone (message : Message fork) (S g p v N L i s a m dg c t sigLen sd hash keyLen : Nat)
    (state : State.TransactionState) (substate : Substate) (rd : ByteArray)
    (evm : Evm fork Nat) : Prop :=
  ∃ S' g' e, Known CODE message 2515 (keyStack e p v N L i s a m dg c t sigLen sd hash keyLen) S'
      (keyFacts message.data p (L - 20) m) g' state substate rd evm ∧
    S' = memSize S (p + 196 + (L - 20)) ∧ e = p + 164 + padded (L - 20) ∧
    g + memoryGasCost S ≤ g' + memoryGasCost S' + 500 + 3 * wordCount (L - 20)

/- About 40 steps, each normalized by `simp`, with the memory's growth named at each write: past
the default budget. -/
set_option maxHeartbeats 4000000 in
/-- The encoder's first word and the key. -/
theorem encode_key (hfork : .shapella ≤ fork)
    {g i s a m c t sigLen sd hash keyLen dg L N p S v B : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hp : 482 ≤ p) (hp2 : p < 2 ^ 32)
    (hS : S % 32 = 0) (hSB : S ≤ B) (hEB : p + 196 + padded (L - 20) ≤ B) (hB : B % 32 = 0)
    (hg : 500 + 3 * wordCount (L - 20) + memoryGasCost B ≤ g + memoryGasCost S) :
    HoareGA fork (Known CODE message 2500
      (encoderStack p v N L i s a m dg c t sigLen sd hash keyLen)
      S [(64, wordBytes (w p))] g state substate rd)
      (KeyDone message S g p v N L i s a m dg c t sigLen sd hash keyLen state substate rd) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold padded at hEB
  unfold encoderStack belowStack headStack
  euntil 2515 B [and_not31]
  refine Triple.of_imp fun evm h => ?_
  have hz := h.read (List.mem_cons_self) (offset := 0) (length := padded (L - 20) - (L - 20))
    (by rw [size_wordBytes]; unfold padded; omega)
  rw [wordBytes_zero, read_zeros (by unfold padded; omega),
    show p + (132 + (L - 20 + 32)) + 0 = p + 164 + (L - 20) by omega] at hz
  simp (disch := omega) only [add_w, and_w, and_not31] at hz
  unfold KeyDone keyStack belowStack headStack
  simp only [Nat.add_assoc]
  refine ⟨_, _, _, hz.mono ?_, ?_, ?_, by omega⟩
  · simp [keyFacts, Nat.add_assoc]
  · subst_vars
    simp (disch := omega) only [memSize_grow]
    congr 1
    omega
  · unfold padded; omega

end CompositeKeyVerifier.Encode
