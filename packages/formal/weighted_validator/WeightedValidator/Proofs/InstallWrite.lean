import WeightedValidator.Proofs.InstallRecord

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

-- Read the id again, derive its key and combine the three new fields with the old padding.
set_option maxHeartbeats 3200000 in
theorem loopWrite {old : U256} {head : Nat} (hf : .shapella ≤ fork)
    (can : CanStore message s) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hid : id < 2 ^ 160) (hw : amount < 2 ^ 24) (hh : head < 2 ^ 160)
    (hp : 128 ≤ p) (top : p + 96 ≤ size) (bound : size ≤ 131072) (hg : 120000 + cost ≤ gas)
    (post : ∀ t u g, cost ≤ g →
      SlotUpdate s t message.currentTarget (ownerSlot message.caller (w id))
        (owner (record s message.currentTarget message.caller id) amount head false) →
      HoareG fork (Known (codeWith imm) message 0x145f
        (old :: frame i n flag key salt q tail)
        size ((64,wordBytes (w (p + 96))) :: facts) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x137e
      (0 :: w p :: old :: frame i n flag key salt q tail)
      size (freshMem p amount head facts) gas s ss .empty) Q := by
  unfold frame freshMem
  cfg_to 0x137f
  refine Triple.seq (load (a := 128) (v := w n) (by validator_code) (by validator_code)
    (by decide) (by simp [data.1]) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x138d
  rw [ltStep hi hn]
  cfg_to 0x13a1
  rw [indexSecond 128 i]
  refine Triple.seq (load (v := w id) (by validator_code) (by validator_code)
    (by omega) (by simp [elem.1]) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x13bb
  rw [mask160 hid]
  scratch 0 with data
  cfg_to 0x13c2
  scratch 32 with data
  cfg_to 0x13ce
  scratch 0 with data
  cfg_to 0x13d0
  scratch 32 with data
  cfg_to 0x13d5
  rw [ownerKey]
  refine Triple.seq (load (v := w amount) (by validator_code) (by validator_code)
    (by omega) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x13d7
  refine loadThen (cost := 115000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x13db
  rw [add_w p 32]
  refine Triple.seq (load (v := w head) (by validator_code) (by validator_code)
    (by omega) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x13e0
  rw [add_w 64 p, Nat.add_comm 64 p]
  refine Triple.seq (load (v := 0) (by validator_code) (by validator_code)
    (by omega) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x145e
  rw [mask24r hw,mask160 hh,packNew _ hw hh]
  refine writeThen (cost := cost) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine keepMem (post t u g' low' (beforeRead same update)) ?_
  intro f mem
  simp only [List.mem_cons] at mem ⊢
  grind

end WeightedValidator.Config.Install
