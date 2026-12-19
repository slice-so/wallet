import CompositeKeyVerifier.Proofs.Loop
import BytecodeLogic.Reads

/-!
# The head of the loop of `_verify`, after calls

From the head of the loop (`0x2b0`), with any return data, which the calls that check members
leave: the exit, and a member that does not parse. The free memory pointer is `0x1e2`, where the
digest left it. `Next` is the frame at the head of the loop for the next member.
-/

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

namespace CompositeKeyVerifier

open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The frame at the head of the loop, at the next member, with at most `cost` gas less. -/
def Next (cost gas i s a next dg c t sigLen sd hash keyLen size : Nat)
    (facts : List (Nat × ByteArray)) (state : State.TransactionState) (substate : Substate)
    (rd : ByteArray) (evm : Evm fork Nat) : Prop :=
  ∃ g, gas ≤ g + cost ∧ Known CODE message 688
    (headStack (i + 1) s a next dg c t sigLen sd hash keyLen) size facts g state substate rd evm

theorem return_refusal_rd {gas : Nat} :
    HoareGA fork (Known CODE message 116 [482#256, 32#256, w 38458136] 544
        [(482, wordBytes
          115792089210356248756420345214020892766250353992003419616917011526809519390720#256),
          (64, wordBytes 482#256)] gas state substate rd)
      (Returned state substate false) := by
  refine Triple.consequence (return_knownGA (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_fact) (by evm_size)) (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

theorem return_acceptance_rd {gas : Nat} :
    HoareGA fork (Known CODE message 116 [482#256, 32#256, w 38458136] 544
        [(482, wordBytes
          1036829295478026037710316140930652791116508914853706801996140073055342821376#256),
          (64, wordBytes 482#256)] gas state substate rd)
      (Returned state substate true) := by
  refine Triple.consequence (return_knownGA (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_fact) (by evm_size)) (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

/- Each path is up to 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `exit`, with any return data. -/
theorem exit_rd {gas i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : c ≤ i) (hg : 400 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        512 [(64, wordBytes 482#256)] gas state substate rd)
      (Returned state substate (decide (s = t ∧ a = sigLen))) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hi' : ¬i < c := by omega
  unfold headStack
  gstep
  by_cases hst : s = t
  · by_cases has : a = sigLen
    · ggo [hi', hst, has]
      simpa [hst, has] using return_acceptance_rd
    · ggo [hi', hst, has]
      simpa [hst, has] using return_refusal_rd
  · ggo [hi', hst]
    simpa [hst] using return_refusal_rd

/- Each path is up to 80 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `member_refuses`, with any return data. -/
theorem member_refuses_rd (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L A : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (hA : beAt message.data (m + 134) 20 = A) (hAb : A < 2 ^ 160)
    (hbad : keyLen < m + 2 ∨ keyLen < m + 2 + L ∨ L < 20 ∨ (L = 20 ∧ A = 0))
    (hg : 1500 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        512 [(64, wordBytes 482#256)] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold headStack
  gstep
  by_cases h1 : keyLen < m + 2
  · ggo [h1, hi]
    exact return_refusal_rd
  have h2 : m + 2 ≤ keyLen := by omega
  by_cases h3 : keyLen < m + 2 + L
  · ggo [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3]
    exact return_refusal_rd
  by_cases h4 : L < 20
  · ggo [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3, h4]
    exact return_refusal_rd
  have h5 : L = 20 ∧ A = 0 := by omega
  obtain ⟨rfl, rfl⟩ := h5
  ggo [h1, hi, beAt_mask2, beAt_mask20, mask20_high hAb, Nat.mul_div_cancel, hL, h3, h4, hA]
  exact return_refusal_rd

end CompositeKeyVerifier
