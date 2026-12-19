import CompositeKeyVerifier.Proofs.VerifierBlock

/-!
# The verifier's answer accepted, with the gas it spends

`result_accepts_cost`: `result_accepts` (`Proofs/VerifierResult.lean`) with a bound on the gas
that the run from `0x6fa` to the head of the loop spends, at most 600.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/- About 30 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- From the frame after the STATICCALL, with the answer accepted, to the head of the loop at the
next member, with at most 600 gas spent. -/
theorem result_accepts_cost (hfork : .shapella ≤ fork)
    {gas p v N L i s a m c t sigLen sd hash keyLen dg size M f r : Nat}
    {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hM : M < 2 ^ 256) (hf : f < 2) (hr : r < 2 ^ 256)
    (hrd : BitVec.ofNat 256 rd.size = w r)
    (hgood : r = 32 ∧ M = SELECTOR_WORD ∧ f = 1)
    (hg : 600 ≤ gas) :
    HoareGA fork (Known CODE message 1786 (w f :: callStack p v N L i s a m dg c t sigLen sd hash
        keyLen) size ((0, wordBytes (w M)) :: facts) gas state substate rd)
      (fun evm => ∃ g, g ≤ gas ∧ gas ≤ g + 600 ∧ Known CODE message 688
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
  have hone : (if r = 32 ∧ M = SELECTOR_WORD ∧ f = 1 then 1 else 0) = 1 := by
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
  exact Triple.of_imp fun evm h => ⟨_, by omega, by omega, h⟩

end CompositeKeyVerifier
