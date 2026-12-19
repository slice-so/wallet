import WeightedValidator.Proofs.InstallKey

namespace WeightedValidator.Config.Install

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}
  {i n id amount p size cost : Nat} {tail : List U256}
  {flag key q salt : U256} {facts : List (Nat × ByteArray)} {Q : Evm fork Nat → Prop}

def freshMem (p amount head : Nat) (facts : List (Nat × ByteArray)) :=
  (p + 64,wordBytes 0) :: (p + 32,wordBytes (w head)) :: (p,wordBytes (w amount)) ::
    (64,wordBytes (w (p + 96))) :: facts

-- Construct the new record in memory from the weight and the current list head.
set_option maxHeartbeats 3200000 in
theorem newRecord {old : U256} (hf : .shapella ≤ fork) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hw : amount < 2 ^ 24) (hp : 128 ≤ p) (top : p + 96 ≤ 131072)
    (hs : 96 ≤ size) (bound : size ≤ 131072) (hg : 160000 + cost ≤ gas)
    (post : ∀ t u g size', ReadsAs t s → cost ≤ g → p + 96 ≤ size' → size' ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0x137e
        (0 :: w p :: old :: frame i n flag key salt q tail)
        size' (freshMem p amount (firstOwner (read s message.currentTarget (slot message.caller 0))) facts)
        g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x1313
      (old :: frame i n flag key salt q tail)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  unfold frame
  cfg_to 0x131d
  scratch 64 with data
  rw [add_w 96 p,Nat.add_comm 96 p]
  cfg_to 0x1322
  refine Triple.seq (load (by validator_code) (by validator_code) (small hn)
    (List.mem_cons_of_mem _ data.2.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x1328
  rw [ltStep hi hn]
  cfg_to 0x133c
  rw [indexSecond _ i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.2) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x1343
  rw [mask24 hw]
  refine store (cost := 108000 + cost) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S G ge _ lim budget
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x1348
  scratch 0 with data
  cfg_to 0x134b
  scratch 32 with data
  cfg_to 0x1351
  refine loadThen (cost := 104000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro t u g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x1378
  rw [show ∀ x, bitwiseAnd 0xffffffffffffffffffffffffffffffffffffffff#256
      (div x 281474976710656#256) = w (firstOwner x) from fun x => (BitVec.and_comm ..).trans (headBits x)]
  rw [add_w p 32, ← slot]
  refine store (cost := 52000 + cost) (by validator_code) (by validator_code)
    lim (by omega) (by omega) ?_
  intro S' G' _ _ lim' budget'
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x137d
  rw [add_w p 64]
  refine store (cost := 1000 + cost) (by validator_code) (by validator_code)
    lim' (by omega) (by omega) ?_
  intro S'' G'' _ endMem lim'' budget''
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  refine keepMem (post t u _ _ same (by omega) (by omega) lim'') ?_
  simp only [freshMem,List.mem_cons]
  grind

end WeightedValidator.Config.Install
