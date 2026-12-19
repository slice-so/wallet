import WeightedValidator.Proofs.OpLayout

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

-- The two pointer writes and the hash retain all six adjacent words of Proposal.
set_option maxHeartbeats 800000 in
/-- validateUserOp hashes the six words and enters its second _hashForMode. -/
theorem proposalStruct {imm : Immutables} {fork : Fork} {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {op : PackedUserOperation}
    {hash size p : Nat} {final mode config threshold : U256}
    (hf : .shapella ≤ fork) (hp : 128 ≤ p) (hb : p ≤ 384) (hs : p + 224 ≤ size) :
    let x := keccak (word PROPOSAL_TYPEHASH ++ word op.sender.toU256.toNat ++ word 0 ++
      word (keccak op.callData).toNat ++ word op.nonce.toNat ++ word config.toNat)
    Hoare fork (KnownAny (codeWith imm) message 0x1b31
      [w (p + 224), 0, final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
      size [(p + 192, wordBytes config), (p + 160, wordBytes op.nonce),
        (p + 128, wordBytes (keccak op.callData)), (p + 96, wordBytes 0),
        (p + 64, wordBytes op.sender.toU256), (p + 32, wordBytes (w PROPOSAL_TYPEHASH)),
        (64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x245b
        [mode, x, w 0x1b54, 0, x, final, mode, config, threshold, 0, w hash, w 68,
          w 0x108, w 0x97003203] size [(64, wordBytes (w (p + 224)))] state substate .empty e ∨ Failed e) := by
  intro x
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  validator_until 6964
  refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
    (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 6972
  rw [sub_w (by omega) (by omega), Nat.add_sub_cancel_left,
    show sub (w 224) 32#256 = w 192 by decide]
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega)]
  ekeep
  validator_until 6976
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by change 96 ≤ size; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  ekeep
  validator_until 6978
  refine Triple.seq (mload_wGA (word := w 192) (by omega) (by validator_code)
    (by validator_code) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 6983
  rw [show add 32#256 (w p) = w (p + 32) by rw [← Nat.add_comm 32 p]; exact add_w 32 p]
  intro e h
  have a := h.join (start := p + 32) (first := wordBytes (w PROPOSAL_TYPEHASH))
    (second := wordBytes op.sender.toU256) (by simp) (by simp [size_wordBytes, Nat.add_assoc])
  have b := a.join (second := wordBytes 0) (List.mem_cons_self ..)
    (by simp [size_wordBytes, Nat.add_assoc])
  have c := b.join (second := wordBytes (keccak op.callData)) (List.mem_cons_self ..)
    (by simp [size_wordBytes, Nat.add_assoc])
  have d := c.join (second := wordBytes op.nonce) (List.mem_cons_self ..)
    (by simp [size_wordBytes, Nat.add_assoc])
  have f := d.join (second := wordBytes config) (List.mem_cons_self ..)
    (by simp [size_wordBytes, Nat.add_assoc])
  have cost : keccak256Cost (w 192) = 66 := by decide
  refine Triple.seq (keccak256_knownGA (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
    (by simp [size_wordBytes, w]) (by rw [cost]; omega)) ?_ e f
  simp only [Nat.reduceAdd, cost]
  validator_until 9307
  refine Triple.of_imp fun _ hk => ?_
  have keepPtr := hk.mono (fewer := [(64, wordBytes (w (p + 224)))]) (by
    intro q hq
    obtain rfl := List.mem_singleton.mp hq
    iterate 5 apply List.mem_cons_of_mem
    exact List.mem_cons_self ..)
  simp only [wordBytes_toNat, w_toNat (show PROPOSAL_TYPEHASH < 2 ^ 256 by decide)] at keepPtr ⊢
  exact ⟨_, keepPtr⟩

end WeightedValidator
