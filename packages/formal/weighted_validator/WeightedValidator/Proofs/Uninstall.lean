import WeightedValidator.Proofs.ClearLoop

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}


-- The zero-total branch returns at once. The live branch reads the head and the proxy flag.
set_option maxHeartbeats 1600000 in
theorem uninstallRun {b : ByteArray} {ids : List Nat} (hf : .shapella ≤ fork)
    (can : CanStore message s) (hb : b.size < 2 ^ 61) (hd : message.data = uninstallData b)
    (path : Linked s message.currentTarget message.caller ids)
    (hg : 380000 + 130000 * ids.length ≤ gas) :
    HoareG fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (Result True (fun z => uninstalls s z message.currentTarget message.caller ids)) := by
  let h := read s message.currentTarget (slot message.caller 0)
  refine Triple.seq (uninstallEntry (gas := gas) (imm := imm) (s := s) (ss := ss)
    hf hb hd (by omega)).toG ?_
  rintro e ⟨g, low, hk⟩
  suffices body : HoareG fork (Known (codeWith imm) message 0x17de
      [w b.size,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)] g s ss .empty)
      (Result True (fun z => uninstalls s z message.currentTarget message.caller ids)) from body e hk
  cfg_to 0x17ed
  refine loadThen (cost := 375000 + 130000 * ids.length) hf
    (by validator_code) (by validator_code) (by omega) ?_
  intro r v g₁ low₁ same
  simp only [Nat.reduceAdd]
  cfg_to 0x17f6
  rw [lowBits, ← slot]
  by_cases zero : total h = 0
  · rw [zero]
    cfg_to 0x13b
    refine finish trivial ?_
    unfold uninstalls
    rw [ite_eq_left zero]
    exact same
  have nz : w (total h) ≠ 0 := by
    intro eq
    have := congrArg BitVec.toNat eq
    rw [w_toNat (Nat.lt_trans (totalBound _) (by decide))] at this
    exact zero this
  cfg_to 0x1809
  refine loadThen (cost := 371000 + 130000 * ids.length) hf
    (by validator_code) (by validator_code) (by omega) ?_
  intro t u g₂ low₂ reads
  simp only [Nat.reduceAdd]
  cfg_to 0x180b
  refine hashThen (cost := 366000 + 130000 * ids.length) (Nat.le_trans (by decide) hf)
    (by validator_code) (by validator_code) (by omega) ?_
  intro hash v' g₃ low₃
  simp only [Nat.reduceAdd]
  cfg_to 0x1850
  rw [headBits,read_eq same]
  have before := (reads.trans same).recordAccountRead (EthLib.Base.toAddressMasked message.caller.toU256)
  refine keepMem (clearLoop hf can (path zero) (firstBound h) before (by omega) ?_) ?_
  · intro z cleared
    unfold uninstalls
    rw [ite_eq_right zero]
    exact cleared
  · simp

end WeightedValidator.Config
