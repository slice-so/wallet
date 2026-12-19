import WeightedValidator.Proofs.InstallDeny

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

-- Execute the loop comparison and first bounds check before reading the id.
set_option maxHeartbeats 1300000 in
theorem loopStart (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hid : id < 2 ^ 160) (hg : 500 + cost ≤ gas)
    (post : ∀ g, cost ≤ g →
      HoareG fork (Known (codeWith imm) message 0x10f7
        (0x1129#256 :: sub (w id) message.caller.toU256 :: frame i n flag key salt q tail)
        size ((64,wordBytes (w p)) :: facts) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x10a2
      (frame i n flag key salt q tail) size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  unfold frame
  cfg_to 0x10a4
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x10ab
  rw [ltStep hi hn]
  cfg_to 0x10c6
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x10cc
  rw [ltStep hi hn,callerMask]
  cfg_to 0x10dc
  rw [index 128 i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x10f7
  rw [mask160 hid]
  exact post _ (by omega)

-- Both loads of the same id and the corresponding weight use independent array bounds checks.
set_option maxHeartbeats 3800000 in
theorem loopInputs (hf : .shapella ≤ fork) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hid : id < 2 ^ 160) (hw : amount < 2 ^ 24)
    (hp : 128 ≤ p) (top : p + 32 ≤ 131072) (bound : size ≤ 131072)
    (hg : 55000 + cost ≤ gas)
    (bad : ¬ (id ≠ message.caller.toU256.toNat ∧ id ≠ 0 ∧ amount ≠ 0) → Closes Q)
    (post : ∀ g, cost ≤ g → id ≠ message.caller.toU256.toNat → id ≠ 0 → amount ≠ 0 →
      HoareG fork (Known (codeWith imm) message 0x11fe (frame i n flag key salt q tail)
        size ((64,wordBytes (w p)) :: facts) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x10a2
      (frame i n flag key salt q tail) size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  refine loopStart (cost := 54000 + cost) ht hi hn data elem hid (by omega) ?_
  intro g low
  unfold frame
  by_cases other : id ≠ message.caller.toU256.toNat
  case neg =>
    rw [(different (by omega : id < 2 ^ 256)).mpr (Classical.byContradiction other)]
    throw_at 0x1128 on (bad (fun h => other h.1)) with hf, bound
  have ne : sub (w id) message.caller.toU256 ≠ 0 :=
    fun h => other ((different (by omega)).mp h)
  cfg_to 0x1144
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x114a
  rw [ltStep hi hn]
  cfg_to 0x115a
  rw [index 128 i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x1175
  rw [mask160 hid]
  by_cases nz : id ≠ 0
  case neg =>
    rw [(different (by omega)).mpr (show id = (0#256).toNat from Classical.byContradiction nz)]
    throw_at 0x11a6 on (bad (fun h => nz h.2.1)) with hf, bound
  have addr : sub (w id) 0#256 ≠ 0 := fun h => nz ((different (by omega)).mp h)
  cfg_to 0x11ab
  refine Triple.seq (load (by validator_code) (by validator_code) (small hn)
    (List.mem_cons_of_mem _ data.2.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x11b1
  rw [ltStep hi hn]
  cfg_to 0x11c1
  rw [index _ i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.2) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x11cc
  rw [mask24 hw]
  by_cases pos : amount ≠ 0
  case neg =>
    rw [Classical.byContradiction pos]
    throw_at 0x11fd on (bad (fun h => pos h.2.2)) with hf, bound
  have positive : sub 0 (w amount) ≠ 0 := nonzeroSub (by omega) pos
  cfg_to 0x11fe
  exact post _ (by omega) other nz pos

end WeightedValidator.Config.Install
