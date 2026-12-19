import CompositeKeyVerifier.Proofs.Member
import CompositeKeyVerifier.Proofs.AnyEntry
import BytecodeLogic.Safe

/-!
# The head of the loop of `_verify` with the free memory pointer anywhere

The checks of verifiers move the free memory pointer: the call data of each STATICCALL stays in
memory. The blocks at the head of the loop that return (`exit_rd`, `member_refuses_rd`,
`entry_refuses`) write the returned word at the free memory pointer; here they are proved for a
pointer `p` from `0x1e2` below `2 ^ 254`, with memory of any size.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

theorem sub_add_32 {p : Nat} (hp : p < 2 ^ 254) : sub (add (32#256) (w p)) (w p) = 32#256 := by
  rw [show (32#256) = w 32 from rfl, add_w, sub_w (by omega) (by omega),
    show 32 + p - p = 32 by omega]

/-- The RETURN of the word of refusal that `verify` wrote at the free memory pointer `p`. -/
theorem return_refusal_ptr {gas p size : Nat} (hp : p < 2 ^ 254) :
    HoareGA fork (Known CODE message 116 [w p, sub (add (32#256) (w p)) (w p), w 38458136] size
        [(p, wordBytes
          115792089210356248756420345214020892766250353992003419616917011526809519390720#256),
          (64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  rw [sub_add_32 hp]
  refine Triple.consequence (return_knownGA (start := w p) (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self) (by evm_size)) (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

/-- The RETURN of the word of acceptance that `verify` wrote at the free memory pointer `p`. -/
theorem return_acceptance_ptr {gas p size : Nat} (hp : p < 2 ^ 254) :
    HoareGA fork (Known CODE message 116 [w p, sub (add (32#256) (w p)) (w p), w 38458136] size
        [(p, wordBytes
          1036829295478026037710316140930652791116508914853706801996140073055342821376#256),
          (64, wordBytes (w p))] gas state substate rd)
      (Returned state substate true) := by
  rw [sub_add_32 hp]
  refine Triple.consequence (return_knownGA (start := w p) (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self) (by evm_size)) (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

/- Each path is up to 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `exit_rd`, with the free memory pointer at `p`. -/
theorem exit_ptr {gas i s a m c t sigLen sd hash keyLen dg p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : c ≤ i) (hp : 482 ≤ p)
    (hp' : p < 2 ^ 254) (hg : 400 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate (decide (s = t ∧ a = sigLen))) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hi' : ¬i < c := by omega
  unfold headStack
  gstep
  by_cases hst : s = t
  · by_cases has : a = sigLen
    · ggow [hi', hst, has]
      simpa [hst, has] using return_acceptance_ptr hp'
    · ggow [hi', hst, has]
      simpa [hst, has] using return_refusal_ptr hp'
  · ggow [hi', hst]
    simpa [hst] using return_refusal_ptr hp'

/- Up to 40 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `member_refuses_ptr` when the key ends inside the member's length. -/
theorem member_refuses_ptr1 (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (h1 : keyLen < m + 2)
    (hp : 482 ≤ p) (hp' : p < 2 ^ 254) (hg : 1500 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold headStack
  gstep
  ggow [h1, hi]
  exact return_refusal_ptr hp'

/- Up to 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `member_refuses_ptr` when the key ends inside the member. -/
theorem member_refuses_ptr2 (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (h1 : ¬keyLen < m + 2) (h3 : keyLen < m + 2 + L)
    (hp : 482 ≤ p) (hp' : p < 2 ^ 254) (hg : 1500 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold headStack
  gstep
  ggow [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3]
  exact return_refusal_ptr hp'

/- Up to 70 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `member_refuses_ptr` when the member is shorter than an address. -/
theorem member_refuses_ptr3 (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (h1 : ¬keyLen < m + 2) (h3 : ¬keyLen < m + 2 + L) (h4 : L < 20)
    (hp : 482 ≤ p) (hp' : p < 2 ^ 254) (hg : 1500 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold headStack
  gstep
  ggow [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3, h4]
  exact return_refusal_ptr hp'

/- About 80 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `member_refuses_ptr` when the member is the zero address. -/
theorem member_refuses_ptr4 (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = 20) (hA : beAt message.data (m + 134) 20 = 0)
    (h1 : ¬keyLen < m + 2) (h3 : ¬keyLen < m + 2 + 20)
    (hp : 482 ≤ p) (hp' : p < 2 ^ 254) (hg : 1500 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold headStack
  gstep
  ggow [h1, hi, beAt_mask2, beAt_mask20, mask20_high (show 0 < 2 ^ 160 by decide),
    Nat.mul_div_cancel, hL, h3, hA]
  exact return_refusal_ptr hp'

/-- `member_refuses_rd`, with the free memory pointer at `p`. -/
theorem member_refuses_ptr (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L A p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (hA : beAt message.data (m + 134) 20 = A) (hAb : A < 2 ^ 160)
    (hbad : keyLen < m + 2 ∨ keyLen < m + 2 + L ∨ L < 20 ∨ (L = 20 ∧ A = 0))
    (hp : 482 ≤ p) (hp' : p < 2 ^ 254) (hg : 1500 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  by_cases h1 : keyLen < m + 2
  · exact member_refuses_ptr1 hfork hb hi h1 hp hp' hg
  by_cases h3 : keyLen < m + 2 + L
  · exact member_refuses_ptr2 hfork hb hi hL hLb h1 h3 hp hp' hg
  by_cases h4 : L < 20
  · exact member_refuses_ptr3 hfork hb hi hL hLb h1 h3 h4 hp hp' hg
  obtain ⟨rfl, rfl⟩ : L = 20 ∧ A = 0 := by omega
  exact member_refuses_ptr4 hfork hb hi hL hA h1 h3 hp hp' hg

/- Two paths of up to 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `entry_refuses`, with the free memory pointer at `p`. -/
theorem entry_refuses_ptr (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg next N p size : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hE : beAt message.data (a + sd) 32 / 2 ^ 248 = i)
    (hst : s < t) (has : a < sigLen)
    (hN : beAt message.data (a + (1 + sd)) 2 = N) (hNb : N < 2 ^ 16)
    (hbad : sigLen < a + 3 ∨ sigLen < a + 3 + N)
    (hp : 482 ≤ p) (hp' : p < 2 ^ 254) (hg : 1500 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 972 (memberStack next i s a m dg c t sigLen sd hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hi : i < 256 := by assumption
  unfold memberStack headStack
  by_cases h3 : sigLen < a + 3
  · ggow [hst, has, hE, mul_pow_div, and_255 hi, isZero_one, isZero_zero, h3]
    exact return_refusal_ptr hp'
  · have h4 : sigLen < a + 3 + N := by omega
    ggow [hst, has, hE, mul_pow_div, and_255 hi, isZero_one, isZero_zero, h3, beAt_mask2, hN,
      Nat.mul_div_cancel, h4]
    exact return_refusal_ptr hp'

end CompositeKeyVerifier
