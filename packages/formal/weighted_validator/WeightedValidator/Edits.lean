import WeightedValidator.Proofs.Add
import WeightedValidator.Proofs.Weight
import WeightedValidator.Proofs.Threshold
import WeightedValidator.Proofs.Remove
import WeightedValidator.Proofs.OpExample

namespace WeightedValidator

open EthLib.Base (Fork Address U256)
open EthLib.Execution EthLib.Execution.Evm
open EthLib.Execution.State (TransactionState Account EMPTY_CODE_HASH)
open BytecodeLogic Config

variable {imm : Immutables} {fork : Fork} {m : Message fork} {s : TransactionState}
  {id amount q prev n : Nat}

theorem setThreshold_sound (u : Substate) (hf : .shapella ≤ fork)
    (hc : m.code = codeWith imm) (hd : m.data = thresholdData q)
    (hv : m.value = 0) (hp : precompileAddress fork m = none)
    (can : CanStore m s) (hq : q < 2 ^ 24) :
    Decides m s u 380000 (canSetThreshold (read s m.currentTarget (slot m.caller 0)) q)
      (fun z => setsThreshold s z m.currentTarget m.caller q) :=
  decidesOfRun hf hc hv hp (fun _ hg => thresholdRun hf hv can hq hd hg)

theorem addOwner_sound (u : Substate) (hf : .shapella ≤ fork)
    (hc : m.code = codeWith imm) (hd : m.data = addData id amount)
    (hv : m.value = 0) (hp : precompileAddress fork m = none)
    (can : CanStore m s) (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24) :
    Decides m s u 400000 (canAdd (read s m.currentTarget (slot m.caller 0))
      (record s m.currentTarget m.caller id) m.caller id amount)
      (fun z => adds s z m.currentTarget m.caller id amount) :=
  decidesOfRun hf hc hv hp (fun _ hg => addRun hf hv can hi hw hd hg)

theorem setWeight_sound (u : Substate) (hf : .shapella ≤ fork)
    (hc : m.code = codeWith imm) (hd : m.data = weightData id amount)
    (hv : m.value = 0) (hp : precompileAddress fork m = none)
    (can : CanStore m s) (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24) :
    Decides m s u 525000 (canSetWeight (read s m.currentTarget (slot m.caller 0))
      (record s m.currentTarget m.caller id) amount)
      (fun z => setsWeight s z m.currentTarget m.caller id amount) :=
  decidesOfRun hf hc hv hp (fun _ hg => weightRun hf hv can hi hw hd hg)

theorem removeOwner_sound (u : Substate) (hf : .shapella ≤ fork)
    (hc : m.code = codeWith imm) (hd : m.data = removeData id)
    (hv : m.value = 0) (hp : precompileAddress fork m = none)
    (can : CanStore m s) (hi : id < 2 ^ 160)
    (loc : Located s m.currentTarget m.caller id prev n) :
    Decides m s u (520000 + 4000 * n) (canRemove (read s m.currentTarget (slot m.caller 0))
      (record s m.currentTarget m.caller id))
      (fun z => removes s z m.currentTarget m.caller id prev) :=
  decidesOfRun hf hc hv hp (fun _ hg => removeRun hf hv can hi hd loc hg)

namespace Config

def emptyRoot : TransactionState :=
  TransactionState.ofBlock
    ⟨⟨(∅ : Std.ExtTreeMap Address Account).insert 0 ⟨1, 0, EMPTY_CODE_HASH⟩,
      ∅, ∅⟩, ∅, ∅, ∅, ∅⟩

theorem accountPresent : (emptyRoot.getAccountOptional 0).isSome = true := by
  simp [emptyRoot, TransactionState.ofBlock, TransactionState.getAccountOptional,
    State.State.getAccountOptional]

theorem emptyTotal : total (read emptyRoot 0 (slot 0 0)) = 0 := by
  simp [total, read, emptyRoot, TransactionState.ofBlock, TransactionState.getStorage,
    State.State.getStorage, State.StorageMap.slot]

theorem liveExample :
    ∃ t : TransactionState, (t.getAccountOptional 0).isSome = true ∧
      total (read t 0 (slot 0 0)) = 1 := by
  obtain ⟨t, h⟩ := TransactionState.exists_setStorage (slot 0 0).toBeBytes 1 accountPresent
  refine ⟨t, ?_, ?_⟩
  · rw [TransactionState.getAccountOptional_setStorage h]; exact accountPresent
  · unfold read
    rw [TransactionState.getStorage_setStorage_self h]
    rfl

end Config

/-- An actual successful assignment, with enough gas for both hash writes. -/
theorem setThreshold_sound_hypotheses (imm : Immutables) :
    ∃ (m : Message .shapella) (s : TransactionState) (q : Nat) (e : Evm .shapella Nat),
      (.shapella : Fork) ≤ .shapella ∧ m.code = codeWith imm ∧ m.data = thresholdData q ∧
      m.value = 0 ∧ precompileAddress .shapella m = none ∧ CanStore m s ∧ q < 2 ^ 24 ∧
      (processMessage .shapella m s .empty).map Subtype.val = .ok e ∧ e.error = none ∧
      setsThreshold s e.state m.currentTarget m.caller q := by
  obtain ⟨s, present, live⟩ := liveExample
  let m := exampleMessage imm .shapella (thresholdData 1) 380000
  have can : CanStore m s := ⟨rfl,present⟩
  have good : canSetThreshold (read s m.currentTarget (slot m.caller 0)) 1 := by
    change canSetThreshold (read s 0 (slot 0 0)) 1
    unfold canSetThreshold
    rw [live]
    decide
  obtain ⟨e, run, bad | ok⟩ := (setThreshold_sound (m := m) (imm := imm) (q := 1) .empty
    (by decide) rfl rfl rfl rfl can (by decide)).2 (Nat.le_refl _)
  · exact (bad.1 good).elim
  exact ⟨m,s,1,e,by decide,rfl,rfl,rfl,rfl,can,by decide,run,ok.2.1,ok.2.2.2⟩

/-- The hypotheses hold at the gas bound. An empty root actually reverts. -/
theorem addOwner_sound_hypotheses (imm : Immutables) :
    ∃ (m : Message .shapella) (s : TransactionState) (id amount : Nat) (e : Evm .shapella Nat),
      (.shapella : Fork) ≤ .shapella ∧ m.code = codeWith imm ∧ m.data = addData id amount ∧
      m.value = 0 ∧ precompileAddress .shapella m = none ∧ CanStore m s ∧ id < 2 ^ 160 ∧
      amount < 2 ^ 24 ∧
      (processMessage .shapella m s .empty).map Subtype.val = .ok e ∧ e.error = some .revert := by
  let m := exampleMessage imm .shapella (addData 1 1) 400000
  have can : CanStore m emptyRoot := ⟨rfl,accountPresent⟩
  obtain ⟨e, run, bad | ok⟩ := (addOwner_sound (m := m) (imm := imm) (id := 1) (amount := 1) .empty
    (by decide) rfl rfl rfl rfl can (by decide) (by decide)).2 (Nat.le_refl _)
  · exact ⟨m,emptyRoot,1,1,e,by decide,rfl,rfl,rfl,rfl,can,by decide,by decide,run,bad.2⟩
  exact (ok.1.1 emptyTotal).elim

/-- The hypotheses hold at the gas bound. An empty root actually reverts. -/
theorem setWeight_sound_hypotheses (imm : Immutables) :
    ∃ (m : Message .shapella) (s : TransactionState) (id amount : Nat) (e : Evm .shapella Nat),
      (.shapella : Fork) ≤ .shapella ∧ m.code = codeWith imm ∧ m.data = weightData id amount ∧
      m.value = 0 ∧ precompileAddress .shapella m = none ∧ CanStore m s ∧ id < 2 ^ 160 ∧
      amount < 2 ^ 24 ∧
      (processMessage .shapella m s .empty).map Subtype.val = .ok e ∧ e.error = some .revert := by
  let m := exampleMessage imm .shapella (weightData 1 1) 525000
  have can : CanStore m emptyRoot := ⟨rfl,accountPresent⟩
  obtain ⟨e, run, bad | ok⟩ := (setWeight_sound (m := m) (imm := imm) (id := 1) (amount := 1) .empty
    (by decide) rfl rfl rfl rfl can (by decide) (by decide)).2 (Nat.le_refl _)
  · exact ⟨m,emptyRoot,1,1,e,by decide,rfl,rfl,rfl,rfl,can,by decide,by decide,run,bad.2⟩
  exact (ok.1.1 emptyTotal).elim

/-- The hypotheses hold at the gas bound. An empty root actually reverts. -/
theorem removeOwner_sound_hypotheses (imm : Immutables) :
    ∃ (m : Message .shapella) (s : TransactionState) (id prev n : Nat) (e : Evm .shapella Nat),
      (.shapella : Fork) ≤ .shapella ∧ m.code = codeWith imm ∧ m.data = removeData id ∧
      m.value = 0 ∧ precompileAddress .shapella m = none ∧ CanStore m s ∧ id < 2 ^ 160 ∧
      Located s m.currentTarget m.caller id prev n ∧
      (processMessage .shapella m s .empty).map Subtype.val = .ok e ∧ e.error = some .revert := by
  let m := exampleMessage imm .shapella (removeData 1) 520000
  have can : CanStore m emptyRoot := ⟨rfl,accountPresent⟩
  have loc : Located emptyRoot m.currentTarget m.caller 1 0 0 :=
    fun valid => (valid.1 emptyTotal).elim
  obtain ⟨e, run, bad | ok⟩ := (removeOwner_sound (m := m) (imm := imm) (id := 1) .empty
    (by decide) rfl rfl rfl rfl can (by decide) loc).2 (Nat.le_refl _)
  · exact ⟨m,emptyRoot,1,0,0,e,by decide,rfl,rfl,rfl,rfl,can,by decide,loc,run,bad.2⟩
  exact (ok.1.1 emptyTotal).elim

end WeightedValidator
