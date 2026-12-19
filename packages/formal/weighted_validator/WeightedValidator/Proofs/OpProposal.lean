import WeightedValidator.Proofs.OpFinal
import BytecodeLogic.Addresses
import WeightedValidator.Proofs.OpCallHash

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

theorem opSender (op : PackedUserOperation) (hash : Nat) :
    loadWord (opCalldata op hash) 68 32 = op.sender.toU256 := by
  rw [loadWord_eq]
  unfold opCalldata opTuple
  rw [beAt_append_right (by sz)]
  simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.reduceSub]
  iterate 12 rw [beAt_append_left (by sz)]
  simp [beAt_word, w, Nat.mod_eq_of_lt op.sender.toU256.isLt]

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {op : PackedUserOperation}
  {hash size p : Nat} {final mode config threshold : U256}

-- The two decoder jumps and the address mask normalize over the full operation stack.
set_option maxHeartbeats 500000 in
/-- The address decoder in validateUserOp returns the sender of the packed operation. -/
theorem proposalSender (hf : .shapella ≤ fork) (hd : message.data = opCalldata op hash) :
    Hoare fork (KnownAny (codeWith imm) message 0x1a8c
      [final, 0, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x1abd
        [op.sender.toU256, w PROPOSAL_TYPEHASH, 0, final, mode, config, threshold, 0,
          w hash, w 68, w 0x108, w 0x97003203]
        size [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 300) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 6845
  rw [hd, w_toNat (show 68 < 2 ^ 256 by decide), opSender, slotMaskRight _ (n := 160) (by decide),
    Nat.mod_eq_of_lt (address_lt op.sender), show w op.sender.toU256.toNat = op.sender.toU256 by simp [w],
    equal, ite_eq_left rfl]
  validator_until 6845
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The tuple decoder checks the offset, the length and the end in three branches.
set_option maxHeartbeats 700000 in
theorem proposalCalls (hf : .shapella ≤ fork) (hd : message.data = opCalldata op hash)
    (hs : message.data.size < 2 ^ 61) :
    let offset := 288 + (encodeBytes op.initCode).size
    Hoare fork (KnownAny (codeWith imm) message 0x1abd
      [op.sender.toU256, w PROPOSAL_TYPEHASH, 0, final, mode, config, threshold, 0,
        w hash, w 68, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x1acb
        [w op.callData.size, w (100 + offset), 0, op.sender.toU256, w PROPOSAL_TYPEHASH, 0,
          final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
        size [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  intro offset
  have hh := opCalls op hash (hd ▸ hs)
  rw [← hd] at hh
  obtain ⟨ho, hl, fit, -⟩ := hh
  change beAt message.data 164 32 = offset at ho
  change beAt message.data (68 + offset) 32 = op.callData.size at hl
  change 100 + offset + op.callData.size ≤ message.data.size at fit
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 6859
  have limit : w (message.data.size - 68 + (2 ^ 256 - 31)) = w (message.data.size - 99) := by
    apply BitVec.eq_of_toNat_eq
    simp only [w, BitVec.toNat_ofNat]
    omega
  have endCheck : signedGreaterThan (w (100 + offset)) (w (message.data.size - op.callData.size)) = 0 := by
    change signedLessThan (w (message.data.size - op.callData.size)) (w (100 + offset)) = 0
    rw [slt_w (by omega) (by omega), ite_eq_right (by omega)]
  cnorm [ho]
  rw [limit, slt_w (by omega) (by omega), ite_eq_left (by omega)]
  validator_until 6859
  cnorm [Nat.add_comm offset 68, hl]
  validator_until 6859
  cnorm [show 32 + (68 + offset) = 100 + offset by omega, endCheck]
  validator_until 6859
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- From the first _hashForMode return through the hash of the proposal's callData. -/
theorem operationCalls (hf : .shapella ≤ fork) (hd : message.data = opCalldata op hash)
    (hs : message.data.size < 2 ^ 61) (hp : 128 ≤ p) (hi : p ≤ size) (hb : p < 2 ^ 64) :
    Hoare fork (KnownAny (codeWith imm) message 0x1a8c
      [final, 0, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x1ae3
        [keccak op.callData, w p, 0, op.sender.toU256, w PROPOSAL_TYPEHASH, 0,
          final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
        (memSize (memSize size (p + op.callData.size)) (p + op.callData.size + 32))
        [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  intro e h
  obtain ⟨a, ha, ka | fail⟩ := proposalSender hf hd e h
  case inr => exact ⟨a, ha, .inr fail⟩
  obtain ⟨b, hb', kb | fail⟩ := proposalCalls hf hd hs a ka
  case inr => exact ⟨b, ha.trans hb', .inr fail⟩
  obtain ⟨c, hc, kc⟩ := proposalCallHash hf hd hs hp hi hb (by simp) b kb
  exact ⟨c, ha.trans (hb'.trans hc), kc⟩

end WeightedValidator
