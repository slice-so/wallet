import WeightedValidator.Proofs.OpLayout
import BytecodeLogic.Layout

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos off next p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf node root offset ret sibling digest : U256}

-- Both orders allocate a length word and two data words before hashing the data.
set_option maxHeartbeats 1600000 in
theorem opMerklePair (ht : tail.length ≤ 40) (hp : 128 ≤ p) (hb : p < 2 ^ 61)
    (hs : size ≤ 2 ^ 62) :
    Hoare fork (KnownAny (codeWith imm) message 0x2dad
      (sibling :: w pos :: node :: tail) size [(64, wordBytes (w p))] state substate rd)
      (fun e => (∃ sz, p + 96 ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        KnownAny (codeWith imm) message 0x2e0d
          (w (merklePair node.toNat sibling.toNat) :: sibling :: w pos :: node :: tail)
          sz [(64, wordBytes (w (p + 96)))] state substate rd e) ∨ Failed e) := by
  refine any_of (cost := 400 + memoryGasCost (2 ^ 62)) (by
    rintro k e ⟨sz, hl, hu, h⟩
    exact ⟨sz, hl, hu, KnownAny.of_addGas h⟩) ?_
  intro gas hg
  validator_until 11696
  by_cases order : node.toNat < sibling.toNat
  case' pos =>
    rw [show lessThan node sibling = 1 by simp [lessThan, order]]
    simp only [merklePair, Nat.min_eq_left (Nat.le_of_lt order), Nat.max_eq_right (Nat.le_of_lt order)]
  case' neg =>
    rw [show lessThan node sibling = 0 by simp [lessThan, order]]
    simp only [merklePair, Nat.min_eq_right (Nat.le_of_not_gt order), Nat.max_eq_left (Nat.le_of_not_gt order)]
  all_goals
    validator_until 11789
    rw [show add (w p) 32#256 = w (p + 32) from add_w p 32]
    proposal_store
    validator_until 11789
    rw [show add (w p) 64#256 = w (p + 64) from add_w p 64]
    proposal_store
    validator_until 11789
    rw [show add 96#256 (w p) = w (p + 96) by rw [← Nat.add_comm 96 p]; exact add_w 96 p,
      sub_w (by omega) (by omega), Nat.add_sub_cancel_left,
      show sub (w 96) 32#256 = w 64 by decide]
    refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
      (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
    rw [w_toNat (by omega)]
    ekeep
    validator_until 11789
    refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
      (by change 96 ≤ _; omega) (by omega)) ?_
    simp only [BitVec.reduceToNat]
    ekeep
    validator_until 11789
    refine Triple.seq (mload_wGA (word := w 64) (by omega) (by validator_code)
      (by validator_code) (by simp) (by omega)) ?_
    simp only [Nat.reduceAdd]
    validator_until 11789
    rw [show add 32#256 (w p) = w (p + 32) by rw [← Nat.add_comm 32 p]; exact add_w 32 p]
    intro e h
    have cost : keccak256Cost (w 64) = 42 := by decide
  · have joined := h.join (start := p + 32) (first := wordBytes sibling)
      (second := wordBytes node) (by simp) (by simp [size_wordBytes, Nat.add_assoc])
    refine Triple.seq (keccak256_knownGA (by validator_code) (by validator_code)
      (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
      (by simp [size_wordBytes, w]) (by rw [cost]; omega)) ?_ e joined
    simp only [Nat.reduceAdd, cost]
    validator_until 11789
    refine Triple.of_imp fun _ hk => ?_
    have keep := hk.mono (fewer := [(64, wordBytes (w (p + 96)))])
      (by intro q hq; obtain rfl := List.mem_singleton.mp hq; simp)
    simp only [wordBytes_toNat] at keep ⊢
    simp only [w, BitVec.ofNat_toNat] at keep ⊢
    exact ⟨_, by omega, by omega, _, keep⟩
  · have joined := h.join (start := p + 32) (first := wordBytes node)
      (second := wordBytes sibling) (by simp) (by simp [size_wordBytes, Nat.add_assoc])
    refine Triple.seq (keccak256_knownGA (by validator_code) (by validator_code)
      (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
      (by simp [size_wordBytes, w]) (by rw [cost]; omega)) ?_ e joined
    simp only [Nat.reduceAdd, cost]
    refine Triple.of_imp fun _ hk => ?_
    have keep := hk.mono (fewer := [(64, wordBytes (w (p + 96)))])
      (by intro q hq; obtain rfl := List.mem_singleton.mp hq; simp)
    simp only [wordBytes_toNat] at keep ⊢
    simp only [w, BitVec.ofNat_toNat] at keep ⊢
    exact ⟨_, by omega, by omega, _, keep⟩

end WeightedValidator
