import WeightedValidator.Proofs.OpProposalChain

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

/-- At any gas the second _hashForMode returns proposalHash or execution fails. -/
theorem operationProposal {imm : Immutables} {fork : Fork} {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {op : PackedUserOperation}
    {hash size : Nat} {final config threshold : U256}
    (hf : .shapella ≤ fork) (hc : constructorValues message.currentTarget imm)
    (hd : message.data = opCalldata op hash) (hs : message.data.size < 2 ^ 61)
    (hm : (if replayableMode op then 384 else 256) ≤ size) (hu : size ≤ 416) :
    let mode := w (replayableMode op).toNat
    let p := if replayableMode op then 384 else 256
    let q := if replayableMode op then 736 else 480
    let x := keccak (word PROPOSAL_TYPEHASH ++ word op.sender.toU256.toNat ++ word 0 ++
      word (keccak op.callData).toNat ++ word op.nonce.toNat ++ word config.toNat)
    let proposal := proposalHash message.currentTarget.toU256.toNat message.blockEnv.chainId.toNat
      config.toNat op
    Hoare fork (KnownAny (codeWith imm) message 0x1a8c
      [final, 0, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => (∃ sz, q ≤ sz ∧ sz ≤ 2 ^ 62 ∧ KnownAny (codeWith imm) message 0x1b54
        [w proposal, 0, x, final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
        sz [(64, wordBytes (w q))] state substate .empty e) ∨ Failed e) := by
  intro mode p q x proposal e h
  have hp : 128 ≤ p ∧ p ≤ 384 := by unfold p; split <;> decide
  change p ≤ size at hm
  obtain ⟨a, ha, ka | fail⟩ := operationCalls hf hd hs hp.1 hm (by omega) e h
  case inr => exact ⟨a, ha, .inr fail⟩
  have len : op.callData.size < 2 ^ 61 := by
    have fit := (opCalls op hash (hd ▸ hs)).2.2.1
    rw [← hd] at fit
    omega
  obtain ⟨b, hb, ⟨sz, hl, hh, kb⟩ | fail⟩ :=
    proposalLayout hd hp.1 hp.2 (memSize_le (memSize_le (by omega) (by omega)) (by omega)) a ka
  case inr => exact ⟨b, ha.trans hb, .inr fail⟩
  obtain ⟨c, hcr, kc | fail⟩ := proposalStruct hf hp.1 hp.2 hl b kb
  case inr => exact ⟨c, ha.trans (hb.trans hcr), .inr fail⟩
  have reach := ha.trans (hb.trans hcr)
  unfold proposal proposalHash q mode
  unfold mode p at kc
  unfold p at hl
  cases hmode : replayableMode op <;> rw [hmode] at kc hl
  · obtain ⟨z, hz, out⟩ := proposalChain (by simpa using hl) hh hf (by simp) hc c kc
    exact ⟨z, reach.trans hz, out⟩
  · obtain ⟨z, hz, out⟩ := proposalReplay (by simpa using hl) hh hf (by simp) c kc
    exact ⟨z, reach.trans hz, out⟩

end WeightedValidator
