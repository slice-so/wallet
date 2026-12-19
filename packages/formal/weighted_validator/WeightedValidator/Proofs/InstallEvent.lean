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

-- Both branches discard the old record and increment the loop counter.
set_option maxHeartbeats 2700000 in
theorem loopEvent {old : U256} (can : CanStore message s) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hp : 128 ≤ p) (top : p + 32 ≤ 131072) (bound : size ≤ 131072) (hg : 55000 + cost ≤ gas)
    (post : ∀ u g size', cost ≤ g → size ≤ size' → size' ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0x10a2
        (frame (i + 1) n flag key salt q tail)
        size' ((64,wordBytes (w p)) :: facts) g s u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x1539
      (old :: frame i n flag key salt q tail)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  unfold frame
  cfg_to 0x153e
  by_cases emit : isZero flag = 0
  case neg =>
    cfg_to 0x10a2
    rw [add_w 1 i,Nat.add_comm 1 i]
    exact post ss _ size (by omega) (Nat.le_refl _) bound
  cfg_to 0x1559
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x155f
  rw [ltStep hi hn]
  cfg_to 0x156f
  rw [index 128 i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x15aa
  refine Triple.seq (load (by validator_code) (by validator_code) (small hn)
    (List.mem_cons_of_mem _ data.2.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x15b0
  rw [ltStep hi hn]
  cfg_to 0x15c0
  rw [index _ i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.2) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x15d2
  refine store (cost := 4000 + cost) (by validator_code) (by validator_code)
    bound top (by omega) ?_
  intro S G ge room lim budget
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x15e0
  have length : sub (add 32#256 (w p)) (w p) = 32#256 := by rw [sub,add,BitVec.sub_eq_iff_eq_add]
  rw [length]
  refine emitThen (cost := 500 + cost) (by validator_code) (by validator_code) can.1
    (.inr (by rw [w_toNat (by omega)]; exact room)) (by decide) (by omega) ?_
  intro u g low
  simp only [Nat.reduceAdd]
  cfg_to 0x10a2
  rw [add_w 1 i,Nat.add_comm 1 i]
  refine keepMem (post u _ S (by omega) ge lim) ?_
  exact fun _ mem => List.mem_cons_of_mem _ mem

end WeightedValidator.Config.Install
