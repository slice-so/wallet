import WeightedValidator.Proofs.LifecycleEntry
import WeightedValidator.Proofs.ConfigPack
import WeightedValidator.Proofs.ConfigTop

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}


theorem occupiedRun {b : ByteArray} (hf : .shapella ≤ fork)
    (hb : b.size < 2 ^ 61) (hd : message.data = installData b)
    (live : total (read s message.currentTarget (slot message.caller 0)) ≠ 0)
    (hg : 5000 ≤ gas) :
    HoareG fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (Result False (fun _ => False)) := by
  refine Triple.seq (installEntry (gas := gas) (imm := imm) (s := s) (ss := ss)
    hf hb hd (by omega)).toG ?_
  rintro e ⟨g, low, hk⟩
  suffices body : HoareG fork (Known (codeWith imm) message 0xe3f
      [w b.size,68#256,314#256,0x6d61fe70#256] 96 [(64,wordBytes 128#256)] g s ss .empty)
      (Result False (fun _ => False)) from body e hk
  cfg_to 0xe4e
  refine loadThen (cost := 1000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g' low' same
  simp only [Nat.reduceAdd]
  cfg_to 0xe58
  rw [lowBits, ← slot, isZero_w (Nat.lt_trans (totalBound _) (by decide)),ite_eq_right live]
  cfg_to 0xe90
  exact reject hf (by validator_code) (by validator_code) (by decide) (fun h => h)

end WeightedValidator.Config
