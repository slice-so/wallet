import WeightedValidator.Proofs.OpProposal

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

macro "proposal_store" : tactic => `(tactic| (
  refine mstore_bGA (B := 2 ^ 62) (by omega) (by validator_code) (by validator_code)
    (by omega) (by omega) (by decide) (by omega) ?_
  rintro _ _ ⟨_, _, _, _, _, _, _, _⟩
  ekeep))

-- Six consecutive stores can each extend the memory left by the callData copy.
set_option maxHeartbeats 1500000 in
/-- validateUserOp lays out the six words of Proposal starting after the length word. -/
theorem proposalLayout {imm : Immutables} {fork : Fork} {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {op : PackedUserOperation}
    {hash size p : Nat} {final mode config threshold : U256}
    (hd : message.data = opCalldata op hash)
    (hp : 128 ≤ p) (hb : p ≤ 384) (hs : size ≤ 2 ^ 62) :
    Hoare fork (KnownAny (codeWith imm) message 0x1ae3
      [keccak op.callData, w p, 0, op.sender.toU256, w PROPOSAL_TYPEHASH, 0,
        final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => (∃ sz, p + 224 ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        KnownAny (codeWith imm) message 0x1b31
          [w (p + 224), 0, final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
          sz [(p + 192, wordBytes config), (p + 160, wordBytes op.nonce),
            (p + 128, wordBytes (keccak op.callData)), (p + 96, wordBytes 0),
            (p + 64, wordBytes op.sender.toU256), (p + 32, wordBytes (w PROPOSAL_TYPEHASH)),
            (64, wordBytes (w p))] state substate .empty e) ∨ Failed e) := by
  refine any_of (cost := 600 + memoryGasCost (2 ^ 62)) (by
    rintro k e ⟨sz, hl, hu, h⟩
    exact ⟨sz, hl, hu, KnownAny.of_addGas h⟩) ?_
  intro g hg
  validator_until 6902
  rw [hd, show (add (w 68) 32#256).toNat = 100 by decide, opNonce,
    show add 32#256 (w p) = w (p + 32) by rw [← Nat.add_comm 32 p]; exact add_w 32 p]
  proposal_store
  validator_until 6932
  rw [slotMask _ (n := 160) (by decide), Nat.mod_eq_of_lt (address_lt op.sender),
    show w op.sender.toU256.toNat = op.sender.toU256 by simp [w]]
  rw [show add (w (p + 32)) 32#256 = w (p + 64) by
    rw [show p + 64 = p + 32 + 32 by omega]; exact add_w _ 32]
  proposal_store
  validator_until 6940
  rw [show add (w (p + 32)) 64#256 = w (p + 96) by
    rw [show p + 96 = p + 32 + 64 by omega]; exact add_w _ 64]
  proposal_store
  validator_until 6945
  rw [show add (w (p + 32)) 96#256 = w (p + 128) by
    rw [show p + 128 = p + 32 + 96 by omega]; exact add_w _ 96]
  proposal_store
  validator_until 6950
  rw [show add (w (p + 32)) 128#256 = w (p + 160) by
    rw [show p + 160 = p + 32 + 128 by omega]; exact add_w _ 128]
  proposal_store
  validator_until 6955
  rw [show add (w (p + 32)) 160#256 = w (p + 192) by
    rw [show p + 192 = p + 32 + 160 by omega]; exact add_w _ 160]
  proposal_store
  validator_until 6961
  rw [show add 192#256 (w (p + 32)) = w (p + 224) by
    rw [show p + 224 = 192 + (p + 32) by omega]; exact add_w 192 _]
  exact Triple.of_imp fun _ h => ⟨_, by omega, by omega, _, h⟩

end WeightedValidator
