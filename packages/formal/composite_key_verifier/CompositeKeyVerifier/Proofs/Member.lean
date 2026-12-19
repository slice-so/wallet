import CompositeKeyVerifier.Proofs.Head

/-!
# A member that parses, and its entry

From the head of the loop of `_verify`, a member that parses brings the code to `0x3cc` with the
end of the member on the stack. There the code takes the next entry of the signature when
fewer than `threshold` members have signed, the signature has bytes left, and the entry's index
is the member's; otherwise it passes the member over. An entry that runs past the end of the
signature makes `verify` return the word of refusal; one that fits brings the code to
`_verifies` (`0x51b`) with the member, the digest and the entry's signature.
-/

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

namespace CompositeKeyVerifier

open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The stack at `0x3cc`: the end of the member, above the stack at the head of the loop. -/
def memberStack (next i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  w next :: headStack i s a m dg c t sigLen sd hash keyLen

/- About 80 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- A member that is an address other than zero. -/
theorem to_member_address (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg A : Nat} {size : Nat}
    {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = 20)
    (hA : beAt message.data (m + 134) 20 = A) (hAb : A < 2 ^ 160)
    (hk : m + 2 + 20 ≤ keyLen) (hA0 : A ≠ 0) (hg : 1500 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size facts gas state substate rd)
      (fun evm => ∃ g, gas ≤ g + 1500 ∧ Known CODE message 972
        (memberStack (m + 2 + 20) i s a m dg c t sigLen sd hash keyLen) size facts g state
        substate rd evm) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have h1 : ¬keyLen < m + 2 := by omega
  have h3 : ¬keyLen < m + 2 + 20 := by omega
  unfold headStack memberStack
  gstep
  ggountil 972 [h1, hi, beAt_mask2, beAt_mask20, mask20_high hAb, Nat.mul_div_cancel, hL,
      h3, hA, hA0]
  refine Triple.of_imp fun evm h => ?_
  rw [show 20 + (m + 2) = m + 22 by omega] at h
  exact ⟨_, by omega, h⟩

/- About 80 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- A member longer than an address. -/
theorem to_member_long (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L : Nat} {size : Nat}
    {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (hk : m + 2 + L ≤ keyLen) (h20 : 20 < L) (hg : 1200 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size facts gas state substate rd)
      (fun evm => ∃ g, gas ≤ g + 1200 ∧ Known CODE message 972
        (memberStack (m + 2 + L) i s a m dg c t sigLen sd hash keyLen) size facts g state
        substate rd evm) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have h1 : ¬keyLen < m + 2 := by omega
  have h3 : ¬keyLen < m + 2 + L := by omega
  have h4 : ¬L < 20 := by omega
  have hl : L ≠ 20 := by omega
  unfold headStack memberStack
  gstep
  ggountil 972 [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3, h4, hl]
  refine Triple.of_imp fun evm h => ?_
  rw [show L + (m + 2) = m + (2 + L) by omega] at h
  exact ⟨_, by omega, h⟩

/- Three paths of up to 40 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- A member whose entry is not next is passed over: fewer than `threshold` members have not
signed, or no byte of the signature is left, or the next entry's index is another. -/
theorem skip_member (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg next e : Nat} {size : Nat}
    {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hE : beAt message.data (a + sd) 32 / 2 ^ 248 = e) (heb : e < 256)
    (hskip : ¬(s < t ∧ a < sigLen ∧ e = i)) (hg : 600 ≤ gas) :
    HoareGA fork (Known CODE message 972 (memberStack next i s a m dg c t sigLen sd hash keyLen)
        size facts gas state substate rd)
      (Next (message := message) 600 gas i s a next dg c t sigLen sd hash keyLen size facts
        state substate rd) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold memberStack headStack Next
  by_cases hst : s < t
  · by_cases has : a < sigLen
    · have hei : e ≠ i := fun h => hskip ⟨hst, has, h⟩
      ggountil 688 [hst, has, hE, mul_pow_div, and_255 heb, hei, isZero_one, isZero_zero]
      rw [one_add_w]
      exact Triple.of_imp fun evm h => ⟨_, by omega, h⟩
    · ggountil 688 [hst, has, isZero_one, isZero_zero]
      rw [one_add_w]
      exact Triple.of_imp fun evm h => ⟨_, by omega, h⟩
  · ggountil 688 [hst, isZero_one, isZero_zero]
    rw [one_add_w]
    exact Triple.of_imp fun evm h => ⟨_, by omega, h⟩

/- Two paths of up to 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- An entry that runs past the end of the signature makes `verify` return the word of
refusal. -/
theorem entry_refuses (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg next N : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hE : beAt message.data (a + sd) 32 / 2 ^ 248 = i)
    (hst : s < t) (has : a < sigLen)
    (hN : beAt message.data (a + (1 + sd)) 2 = N) (hNb : N < 2 ^ 16)
    (hbad : sigLen < a + 3 ∨ sigLen < a + 3 + N) (hg : 1500 ≤ gas) :
    HoareGA fork (Known CODE message 972 (memberStack next i s a m dg c t sigLen sd hash keyLen)
        512 [(64, wordBytes 482#256)] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hi : i < 256 := by assumption
  unfold memberStack headStack
  by_cases h3 : sigLen < a + 3
  · ggo [hst, has, hE, mul_pow_div, and_255 hi, isZero_one, isZero_zero, h3]
    exact return_refusal_rd
  · have h4 : sigLen < a + 3 + N := by omega
    ggo [hst, has, hE, mul_pow_div, and_255 hi, isZero_one, isZero_zero, h3, beAt_mask2, hN,
      Nat.mul_div_cancel, h4]
    exact return_refusal_rd

/-- The stack at `_verifies` (`0x51b`): the entry's signature (its length and offset in the call
data), the digest, the member (its length and offset), the return address `0x4cb`, the end of
the entry and the end of the member, above the stack at the head of the loop. -/
def verifiesStack (N L i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  w N :: w (a + 3 + sd) :: w dg :: w L :: w (m + 134) :: 1227#256 :: w (a + 3 + N) ::
    w (m + 2 + L) :: headStack i s a m dg c t sigLen sd hash keyLen

/- About 70 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- An entry that fits brings the code to `_verifies`. -/
theorem to_verifies (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L N : Nat} {size : Nat}
    {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hk : m + 2 + L ≤ keyLen) (h20 : 20 ≤ L) (hLb : L < 2 ^ 16)
    (hE : beAt message.data (a + sd) 32 / 2 ^ 248 = i)
    (hst : s < t) (has : a < sigLen)
    (hN : beAt message.data (a + (1 + sd)) 2 = N) (hNb : N < 2 ^ 16)
    (hend : a + 3 + N ≤ sigLen) (hg : 1300 ≤ gas) :
    HoareGA fork (Known CODE message 972
        (memberStack (m + 2 + L) i s a m dg c t sigLen sd hash keyLen) size facts gas state
        substate rd)
      (fun evm => ∃ g, gas ≤ g + 1300 ∧ Known CODE message 1307
        (verifiesStack N L i s a m dg c t sigLen sd hash keyLen) size facts g state substate rd
        evm) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hi : i < 256 := by assumption
  have h3 : ¬sigLen < a + 3 := by omega
  have h4 : ¬sigLen < a + 3 + N := by omega
  have hkm : ¬keyLen < m + 2 + L := by omega
  unfold memberStack headStack verifiesStack
  ggountil 1307 [hst, has, hE, mul_pow_div, and_255 hi, isZero_one, isZero_zero, h3, beAt_mask2,
    hN, Nat.mul_div_cancel, h4, hkm]
  refine Triple.of_imp fun evm h => ?_
  rw [add_w, show m + (2 + L) - (m + 2) = L by omega, show N + (a + 3) = a + (3 + N) by omega,
    show a + 3 + sd = a + (3 + sd) by omega] at h
  rw [sub_w (a := a + (3 + N)) (b := a + 3) (by omega) (by omega),
    show a + (3 + N) - (a + 3) = N by omega] at h
  exact ⟨_, by omega, h⟩

end CompositeKeyVerifier
