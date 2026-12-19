import CompositeKeyVerifier.Proofs.EncodeRules

/-!
# From `_verifies` to the ABI encoder, for a member longer than an address

From `_verifies` (`0x51b`), a member of `L > 20` bytes takes the branch of ERC-7913: the code
reads the verifier, the member's first 20 bytes, and slices the rest of the member as the key,
then calls Solidity's ABI encoder (`0x9c0`) with the head at `p + 36`, `p` the free memory pointer.
Nothing is written to memory on the way.
-/

namespace CompositeKeyVerifier.Encode

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- What the code keeps below the operands of the encoder: the verifier `v`, the return address
`0xcf`, and the stack at `_verifies`. -/
def belowStack (v N L i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  w v :: 207#256 :: 0 :: w N :: w (a + 3 + sd) :: w dg :: w L :: w (m + 134) :: 1227#256 ::
    w (a + 3 + N) :: w (m + 2 + L) :: headStack i s a m dg c t sigLen sd hash keyLen

/-- The stack at the encoder (`0x9c0`): the head at `p + 36`, the key (its length `L - 20` and
offset `m + 154` in the call data), the digest, the entry's signature, the return address
`0x5b9`. -/
def encoderStack (p v N L i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  w (p + 36) :: 96#256 :: w (p + 36) :: w N :: w (a + 3 + sd) :: w dg :: w (L - 20) ::
    w (m + 154) :: 1465#256 :: belowStack v N L i s a m dg c t sigLen sd hash keyLen

/- About 90 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- From `_verifies` to the first MSTORE of the encoder, for a member longer than an address. -/
theorem to_encoder (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L N p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hg : 500 ≤ gas) :
    HoareGA fork (Known CODE message 1307 (verifiesStack N L i s a m dg c t sigLen sd hash keyLen)
      size [(64, wordBytes (w p))] gas state substate rd)
      (fun evm => ∃ g, gas ≤ g + 500 ∧ Known CODE message 2500
        (encoderStack p (beAt message.data (m + 134) 20) N L i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] g state substate rd evm) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hA : beAt message.data (m + 134) 20 < 2 ^ 160 := by
    have := beAt_lt message.data (m + 134) 20; simpa using this
  unfold verifiesStack headStack
  ggountil 1347 []
  rw [add_neg20 (show 20 ≤ L by omega) (by omega)]
  have hnz : w (L - 20) ≠ 0 := fun h => by
    have := congrArg BitVec.toNat h
    rw [w_toNat (by omega)] at this
    simp at this; omega
  gstep
  ggountil 2500 [Nat.mul_div_cancel, mul_pow_div, beAt_mask20]
  refine Triple.of_imp fun evm h => ⟨gas - 421, by omega, ?_⟩
  simp (disch := (first | omega | exact beAt32_lt _ _)) only [add_w, sub_w] at h
  unfold encoderStack belowStack headStack
  simp only [Nat.add_comm _ p, Nat.add_assoc, Nat.add_comm 20] at h ⊢
  exact h

end CompositeKeyVerifier.Encode
