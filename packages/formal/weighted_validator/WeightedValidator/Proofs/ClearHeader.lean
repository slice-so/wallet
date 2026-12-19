import WeightedValidator.Proofs.LifecycleEntry
import WeightedValidator.Proofs.RemoveLoop
import WeightedValidator.Proofs.ConfigTop

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {flag x len : U256} {r : TransactionState} {effect : TransactionState → Prop}

private theorem clearHashes (hf : .shapella ≤ fork) (can : CanStore message s)
    (same : ReadsAs r s) (hg : 230000 ≤ gas)
    (post : ∀ t z, SlotUpdate s t message.currentTarget (slot message.caller 2) 0 →
      SlotUpdate t z message.currentTarget (slot message.caller 3) 0 → effect z) :
    HoareG fork (Known (codeWith imm) message 0x19bd
      [x,flag,len,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)]
      gas r ss .empty) (Result True effect) := by
  cfg_to 0x19d3
  refine writeThen (cost := 115000) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g low update
  simp only [Nat.reduceAdd]
  cfg_to 0x19db
  refine writeThen (cost := 1000) hf (by validator_code) (by validator_code)
    (canWrite (canRead can same) update) (by omega) ?_
  intro z v g' low' written
  simp only [Nat.reduceAdd]
  cfg_to 0x13b
  exact finish trivial (post t z (beforeRead same update) written)

-- Follow both branches of the optional ConfigurationRemoved log.
set_option maxHeartbeats 1500000 in
private theorem clearEvent (hf : .shapella ≤ fork) (can : CanStore message s) (hg : 240000 ≤ gas)
    (post : ∀ t z, SlotUpdate s t message.currentTarget (slot message.caller 2) 0 →
      SlotUpdate t z message.currentTarget (slot message.caller 3) 0 → effect z) :
    HoareG fork (Known (codeWith imm) message 0x197f
      [x,flag,len,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)]
      gas s ss .empty) (Result True effect) := by
  cfg_to 0x1984
  by_cases emit : isZero flag = 0
  · cfg_to 0x1994
    refine loadThen (cost := 235000) hf (by validator_code) (by validator_code) (by omega) ?_
    intro r u g low same
    simp only [Nat.reduceAdd]
    cfg_to 0x19bc
    refine emitThen (cost := 230000) (by validator_code) (by validator_code) can.1
      (by decide) (by decide) (by omega) ?_
    intro v g' low'
    simp only [Nat.reduceAdd]
    refine keepMem (clearHashes hf can same low' post) ?_
    simp
  · cfg_to 0x19bd
    exact clearHashes hf can (ReadsAs.refl s) (by omega) post

theorem clearHeader (hf : .shapella ≤ fork) (can : CanStore message s) (hg : 360000 ≤ gas)
    (same : ReadsAs r s) (post : ∀ z, Clears message.currentTarget message.caller z s [] → effect z) :
    HoareG fork (Known (codeWith imm) message 0x194a
      [x,flag,len,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)]
      gas r ss .empty) (Result True effect) := by
  cfg_to 0x195a
  refine loadThen (cost := 355000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro b c g low reads
  simp only [Nat.reduceAdd]
  cfg_to 0x197e
  rw [read_eq same]
  have clear (v : U256) :
      bitwiseAnd 0xffffffff00000000000000000000000000000000000000000000000000000000#256 v =
      header v 0 0 0 0 := by
    simp only [header, bitwiseAnd, w, Nat.zero_mul, BitVec.or_zero]
    exact BitVec.and_comm ..
  rw [clear]
  have before := reads.trans same
  refine writeThen (cost := 240000) hf (by validator_code) (by validator_code)
    (canRead can before) (by omega) ?_
  intro t u g' low' update
  refine keepMem (clearEvent hf (canWrite (canRead can before) update) low' ?_) ?_
  · exact fun y z hy hz => post z (.nil (beforeRead before update) hy hz)
  · simp

end WeightedValidator.Config
