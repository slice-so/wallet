import WeightedValidator.Proofs.InstallDeny
import WeightedValidator.Proofs.InstallKey

namespace WeightedValidator.Config.Install

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic GasCosts

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}
  {i n id amount p size cost : Nat} {tail : List U256}
  {flag key q salt : U256} {facts : List (Nat × ByteArray)} {Q : Evm fork Nat → Prop}

-- Push the current id onto the front of the list.
set_option maxHeartbeats 1600000 in
theorem loopHead {old : U256} (hf : .shapella ≤ fork)
    (can : CanStore message s) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hid : id < 2 ^ 160) (hs : 96 ≤ size) (hg : 120000 + cost ≤ gas)
    (post : ∀ t u g, cost ≤ g →
      SlotUpdate s t message.currentTarget (slot message.caller 0)
        (putHead (read s message.currentTarget (slot message.caller 0)) id) →
      HoareG fork (Known (codeWith imm) message 0x14da
        (old :: frame i n flag key salt q tail)
        size ((64,wordBytes (w p)) :: facts) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x145f
      (old :: frame i n flag key salt q tail)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  unfold frame
  cfg_to 0x1460
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x146a
  rw [ltStep hi hn]
  cfg_to 0x147e
  rw [indexSecond 128 i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x1483
  scratch 0 with data
  cfg_to 0x1487
  scratch 32 with data
  cfg_to 0x148e
  refine loadThen (cost := 115000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x14d9
  rw [mask160r hid, mulField 281474976710656 id]
  refine writeThen (cost := cost) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine keepMem (post t u g' low' (beforeRead same update)) ?_
  exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

-- Check 24-bit addition before storing the new total in the header.
set_option maxHeartbeats 2400000 in
theorem loopTotal {old : U256} (hf : .shapella ≤ fork)
    (can : CanStore message s) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hw : amount < 2 ^ 24) (hs : 96 ≤ size) (hg : 120000 + cost ≤ gas)
    (bad : ¬ (total (read s message.currentTarget (slot message.caller 0)) + amount < 2 ^ 24) → Closes Q)
    (post : ∀ t u g, cost ≤ g →
      total (read s message.currentTarget (slot message.caller 0)) + amount < 2 ^ 24 →
      SlotUpdate s t message.currentTarget (slot message.caller 0)
        (putTotal (read s message.currentTarget (slot message.caller 0)) amount) →
      HoareG fork (Known (codeWith imm) message 0x1539
        (old :: frame i n flag key salt q tail)
        size ((64,wordBytes (w p)) :: facts) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x14da
      (old :: frame i n flag key salt q tail)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  unfold frame
  cfg_to 0x14db
  refine Triple.seq (load (by validator_code) (by validator_code) (small hn)
    (List.mem_cons_of_mem _ data.2.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x14e5
  rw [ltStep hi hn]
  cfg_to 0x14f9
  rw [indexSecond _ i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.2) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x14fe
  scratch 0 with data
  cfg_to 0x1502
  scratch 32 with data
  cfg_to 0x1508
  refine loadThen (cost := 117000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x37da
  let h := read s message.currentTarget (slot message.caller 0)
  have limit := totalBound h
  rw [← slot,mask24 hw,lowBits h,mask24 (totalBound h),add_w, Nat.add_comm amount,
    greaterThan_w (by omega) (by decide)]
  by_cases fit : total h + amount < 2 ^ 24
  case neg =>
    rw [ite_eq_left (show total h + amount > 16777215 by omega)]
    cfg_to 0x3767
    scratch 0 with data
    cfg_to 0x376c
    refine Triple.seq (mstore_inGA (start := 4#256) (by validator_code) (by validator_code)
      (by change 4 + 32 ≤ size; omega) (by omega)).toG ?_
    simp only [Nat.reduceAdd]
    cfg_to 0x3770
    exact closeError hf (by validator_code) (by validator_code) (by change 0+36 ≤ size; omega) (bad fit)
  rw [ite_eq_right (show ¬total h + amount > 16777215 by omega)]
  cfg_to 0x1522
  have expCost : OPCODE_EXP_BASE + (gasSchedule fork).OPCODE_EXP_PER_BYTE * exponentBytes 0 = 10 := by
    rw [show exponentBytes 0 = 0 by decide,Nat.mul_zero,Nat.add_zero]; rfl
  refine Triple.seq (Known.of_atGA fun _ => expGA (by validator_code) (by validator_code)
    (by rw [expCost]; omega)).toG ?_
  simp only [Nat.reduceAdd, expCost, show Evm.exp 256#256 0 = 1#256 by decide]
  cfg_to 0x1524
  refine loadThen (cost := 114000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro b c g' low' reads
  simp only [Nat.reduceAdd]
  cfg_to 0x1537
  rw [mask24 fit,read_eq same]
  unfold bitwiseOr bitwiseAnd mul
  rw [BitVec.mul_one,BitVec.or_comm,BitVec.and_comm]
  have before := reads.trans same
  refine writeThen (cost := 100 + cost) hf (by validator_code) (by validator_code)
    (canRead can before) (by omega) ?_
  intro t u g'' low'' update
  simp only [Nat.reduceAdd]
  cfg_to 0x1539
  refine keepMem (post t u _ (by omega) fit (beforeRead before update)) ?_
  exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

end WeightedValidator.Config.Install
