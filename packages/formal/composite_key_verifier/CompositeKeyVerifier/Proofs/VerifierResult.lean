import CompositeKeyVerifier.Proofs.Member
import BytecodeLogic.Reads

/-!
# The verifier's answer

After the STATICCALL to an ERC-7913 member's verifier, the code accepts the member when the call
succeeded and returned 32 bytes whose word is the selector of `verify`; then it moves to the loop
head with the next member. Otherwise it returns the word of refusal.
-/

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

namespace CompositeKeyVerifier

open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The stack at `0x6fa`, after the STATICCALL, below its flag. -/
def callStack (p v N L i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  1036829295478026037710316140930652791116508914853706801996140073055342821376#256 :: 0 ::
    w p :: w v :: 207#256 :: 0 :: w N :: w (a + 3 + sd) :: w dg :: w L :: w (m + 134) ::
    1227#256 :: w (a + 3 + N) :: w (m + 2 + L) :: headStack i s a m dg c t sigLen sd hash keyLen

theorem cond_word {M f r : Nat} (hM : M < 2 ^ 256) (hf : f < 2) (hr : r < 2 ^ 256) :
    bitwiseAnd (bitwiseAnd (equal (w r) 32#256)
      (equal (w M) 1036829295478026037710316140930652791116508914853706801996140073055342821376#256))
      (w f) =
    w (if r = 32 ∧ M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 ∧
      f = 1 then 1 else 0) := by
  rw [show (32#256) = w 32 from rfl,
    show (1036829295478026037710316140930652791116508914853706801996140073055342821376#256) =
      w 1036829295478026037710316140930652791116508914853706801996140073055342821376 from rfl,
    equal_w hr (by decide), equal_w hM (by decide)]
  by_cases h1 : r = 32 <;>
    by_cases h2 : M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 <;>
    rcases (by omega : f = 0 ∨ f = 1) with rfl | rfl <;> simp [h1, h2] <;> decide

/-- The RETURN of the word of refusal that `verify` wrote at the free memory pointer `q`. -/
theorem return_refusal_at {gas q size : Nat} {facts : List (Nat × ByteArray)} (hq : q < 2 ^ 256)
    (hfact : (q, wordBytes
      115792089210356248756420345214020892766250353992003419616917011526809519390720#256) ∈
        facts) :
    HoareGA fork (Known CODE message 116 [w q, w 32, w 38458136] size facts gas state substate rd)
      (Returned state substate false) := by
  refine Triple.consequence (return_knownGA (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat hq]; exact hfact) (by rw [size_wordBytes, w_toNat (by decide)]))
    (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

/- About 30 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
theorem result_accepts (hfork : .shapella ≤ fork)
    {gas p v N L i s a m c t sigLen sd hash keyLen dg size M f r : Nat}
    {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hM : M < 2 ^ 256) (hf : f < 2) (hr : r < 2 ^ 256)
    (hrd : BitVec.ofNat 256 rd.size = w r)
    (hgood : r = 32 ∧
      M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 ∧ f = 1)
    (hg : 600 ≤ gas) :
    HoareGA fork (Known CODE message 1786 (w f :: callStack p v N L i s a m dg c t sigLen sd hash
        keyLen) size ((0, wordBytes (w M)) :: facts) gas state substate rd)
      (fun evm => ∃ g, Known CODE message 688
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t sigLen sd hash keyLen) size
        ((0, wordBytes (w M)) :: facts) g state substate rd evm) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold callStack headStack
  ggountil 1794 []
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) (by simp [STACK_LIMIT])) ?_
  rw [hrd]
  ggountil 1231 []
  have hone : (if r = 32 ∧ M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 ∧ f = 1 then 1 else 0) = 1 := by
    simp only [hgood, and_self, ite_true]
  rw [cond_word hM hf hr, hone]
  ggountil 688 [Nat.add_assoc]
  rw [sub_max_w]
  have hnz : w (s + 1) ≠ 0 := fun h => by
    have := congrArg BitVec.toNat h
    rw [w_toNat (by omega)] at this
    simp at this
  ggountil 688 [Nat.add_assoc]
  rw [one_add_w, one_add_w]
  exact Triple.of_imp fun evm h => ⟨_, h⟩

/- About 40 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
theorem result_refuses (hfork : .shapella ≤ fork)
    {gas p q v N L i s a m c t sigLen sd hash keyLen dg size M f r : Nat}
    {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hq : 96 ≤ q)
    (hq' : q < 2 ^ 64)
    (hM : M < 2 ^ 256) (hf : f < 2) (hr : r < 2 ^ 256)
    (hrd : BitVec.ofNat 256 rd.size = w r)
    (hbad : ¬(r = 32 ∧
      M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 ∧ f = 1))
    (hg : 600 + growth size (q + 32) ≤ gas) :
    HoareGA fork (Known CODE message 1786 (w f :: callStack p v N L i s a m dg c t sigLen sd hash
        keyLen) size ((0, wordBytes (w M)) :: (64, wordBytes (w q)) :: facts) gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold callStack headStack
  ggountil 1794 []
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) (by simp [STACK_LIMIT])) ?_
  rw [hrd]
  ggountil 1231 []
  have hzero : (if r = 32 ∧ M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 ∧ f = 1 then 1 else 0) = 0 := by
    simp only [hbad, ite_false]
  rw [cond_word hM hf hr, hzero]
  ggountil 116 []
  gwstep
  ggountil 116 []
  rw [show (32#256) = w 32 from rfl, add_w, sub_w (by omega) (by omega),
    show 32 + q - q = 32 by omega]
  exact return_refusal_at (by omega) List.mem_cons_self

end CompositeKeyVerifier
