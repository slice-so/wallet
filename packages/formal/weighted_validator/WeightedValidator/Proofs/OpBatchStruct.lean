import WeightedValidator.Proofs.OpLayout

namespace WeightedValidator
open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos off next p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf node root offset ret sibling digest : U256}

-- The common encoder records the length and hashes only the two words after it.
set_option maxHeartbeats 650000 in
theorem opBatchStruct {tag : U256} (ht : tail.length ≤ 40)
    (hp : 128 ≤ p) (hb : p < 2 ^ 60) (hs : p + 96 ≤ size) :
    Hoare fork (KnownAny (codeWith imm) message 0x2210 (w (p + 96) :: tail)
      size [(p + 64, wordBytes root), (p + 32, wordBytes tag), (64, wordBytes (w p))]
      state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x28d4
        (keccak (word tag.toNat ++ word root.toNat) :: tail)
        size [(64, wordBytes (w (p + 96)))] state substate rd e ∨ Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 8731
  rw [sub_w (by omega) (by omega), Nat.add_sub_cancel_left,
    show sub (w 96) 32#256 = w 64 by decide]
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega)]
  ekeep
  validator_until 8735
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by change 96 ≤ size; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  ekeep
  validator_until 8737
  refine Triple.seq (mload_wGA (word := w 64) (by omega) (by validator_code)
    (by validator_code) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 8742
  rw [show add 32#256 (w p) = w (p + 32) by rw [← Nat.add_comm 32 p]; exact add_w 32 p]
  intro e h
  have joined := h.join (start := p + 32) (first := wordBytes tag)
    (second := wordBytes root) (by simp) (by simp [size_wordBytes, Nat.add_assoc])
  have cost : keccak256Cost (w 64) = 42 := by decide
  refine Triple.seq (keccak256_knownGA (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
    (by simp [size_wordBytes, w]) (by rw [cost]; omega)) ?_ e joined
  simp only [Nat.reduceAdd, cost]
  validator_until 10452
  refine Triple.of_imp fun _ hk => ?_
  have keep := hk.mono (fewer := [(64, wordBytes (w (p + 96)))])
    (by intro q hq; obtain rfl := List.mem_singleton.mp hq; simp)
  simp only [wordBytes_toNat] at keep
  exact ⟨_, keep⟩

-- Both call sites allocate the same two-word encoding with different stack depths.
set_option maxHeartbeats 1300000 in
theorem opBatchEncode (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hp : 128 ≤ p) (hb : p < 2 ^ 60) (hu : size ≤ 2 ^ 62)
    (second : Bool) (pr cursor root proposal : U256) :
    let rest := pr :: cursor :: root :: tail
    let args := message.caller.toU256 :: 0 :: w 0x255e :: rest
    let input := if second then proposal :: args else rest
    let output := if second then w 0x254c :: proposal :: args else w 0x2510 :: args
    let tag := if second then USER_OPERATIONS_TYPEHASH else PROPOSALS_TYPEHASH
    let value := if second then root else pr
    Hoare fork (KnownAny (codeWith imm) message (if second then 0x2510 else 0x24cc)
      input size [(64, wordBytes (w p))] state substate rd)
      (fun e => (∃ sz, p + 96 ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        KnownAny (codeWith imm) message 0x2210 (w (p + 96) :: output) sz
          [(p + 64, wordBytes value), (p + 32, wordBytes (w tag)), (64, wordBytes (w p))]
          state substate rd e) ∨ Failed e) := by
  intro rest args input output tag value
  refine any_of (cost := 250 + memoryGasCost (2 ^ 62)) (by
    rintro k e ⟨sz, hl, hh, h⟩
    exact ⟨sz, hl, hh, KnownAny.of_addGas h⟩) ?_
  intro gas hg
  unfold input output args rest tag value
  cases second <;> simp only [Bool.false_eq_true, ite_false, ite_true]
  all_goals
    validator_until 8720
    rw [show add (w p) 32#256 = w (p + 32) from add_w p 32]
    proposal_store
    validator_until 8720
    rw [show add (w p) 64#256 = w (p + 64) from add_w p 64]
    proposal_store
    validator_until 8720
    rw [show add 96#256 (w p) = w (p + 96) by rw [← Nat.add_comm 96 p]; exact add_w 96 p]
    exact Triple.of_imp fun _ h => ⟨_, by omega, by omega, _, h⟩

end WeightedValidator
