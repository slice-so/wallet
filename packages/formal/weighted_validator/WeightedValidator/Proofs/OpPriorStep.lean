import WeightedValidator.Proofs.OpPrior
import WeightedValidator.Proofs.OpPriorWeight
import WeightedValidator.Proofs.OpRevert

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- After recovery, a continuing prior iteration has a strictly larger signer, stored
in the next array slot, and adds its positive installed weight. Both refusals revert. -/
theorem opPriorStep {dest : U256} {imm : Immutables} {fork : Fork} {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {size p n i total free : Nat}
    {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
    {prev old value ends threshold len start final proposal : U256}
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 26)
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) (hn : n < 2 ^ 61) (hi : i < n)
    (hs : p + 32 + 32 * n ≤ size) (sum : total ≤ i * 2 ^ 24)
    (low : 128 ≤ free) (high : free < 2 ^ 80)
    (ptr : (64, wordBytes (w free)) ∈ facts) (hc : (p, wordBytes (w n)) ∈ facts)
    (hm : ∀ q ∈ facts, 64 ≤ q.1 ∧
      (q.1 + q.2.size ≤ p + 32 + 32 * i ∨ p + 32 + 32 * n ≤ q.1)) :
    let id := value.toNat % 2 ^ 160
    let weight := (installed state message.currentTarget message.caller).weight id
    let rest := ends :: 0 :: threshold :: len :: start :: final :: proposal ::
      message.caller.toU256 :: 0 :: dest :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x2623
      (value :: w i :: w p :: prev :: old :: w total :: rest) size facts state substate rd)
      (fun e => (∃ st ss, ReadsAs st state ∧ prev.toNat % 2 ^ 160 < id ∧ 0 < weight ∧
        KnownAny (codeWith imm) message 0x25f7
          (w (i + 1) :: w p :: value :: value :: w (total + weight) :: rest)
          size ((p + 32 + 32 * i, wordBytes (w id)) :: facts) st ss rd e) ∨ Failed e) := by
  intro id weight rest
  have room : (w total :: rest).length ≤ 37 := by simp [rest]; omega
  refine Hoare.any_seq (opPriorOrder room) ?_
  intro e test
  split at test
  case isFalse =>
    obtain ⟨g, hk⟩ := test
    obtain ⟨z, steps, fail⟩ := opPriorRevert hf (by simp [rest]; omega) low high false e
      ⟨g, hk.mono (by simpa only [List.forall_mem_singleton] using ptr)⟩
    exact ⟨z, steps, .inr fail⟩
  rename_i ordered
  obtain ⟨a, ha, stored | fail⟩ := opPriorStore room hb hn hi hs hc (fun q h => (hm q h).2) e test
  case inr => exact ⟨a, ha, .inr fail⟩
  have keep : ∀ q ∈ (p + 32 + 32 * i, wordBytes (w id)) :: facts, 64 ≤ q.1 := by
    simp only [List.forall_mem_cons]
    exact ⟨by omega, fun q h => (hm q h).1⟩
  obtain ⟨b, hb', ⟨st, ss, reads, result⟩ | fail⟩ :=
    opPriorWeight hf (by omega) keep ht a stored
  case inr => exact ⟨b, ha.trans hb', .inr fail⟩
  split at result
  · obtain ⟨g, hk⟩ := result
    obtain ⟨z, steps, fail⟩ := opPriorRevert hf (by simp [opLastStack]; omega) low high true b
      ⟨g, hk.mono (by simp only [List.forall_mem_singleton]; exact List.mem_cons_of_mem _ ptr)⟩
    exact ⟨z, ha.trans (hb'.trans steps), .inr fail⟩
  rename_i nonzero
  have hw : weight < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
  obtain ⟨z, steps, done | fail⟩ := opPriorAdvance (tail := rest) (weight := weight)
    (total := total) (by simp [rest]; omega) (by omega) b result
  · exact ⟨z, ha.trans (hb'.trans steps), .inl ⟨st, ss, reads, ordered, Nat.pos_of_ne_zero nonzero, done⟩⟩
  · exact ⟨z, ha.trans (hb'.trans steps), .inr fail⟩

end WeightedValidator
