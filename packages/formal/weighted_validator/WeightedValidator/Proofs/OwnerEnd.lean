import WeightedValidator.Proofs.ConfigChanged

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {p size : Nat} {sum quorum amount id sel flag : U256}
  {valid : Prop} {effect : TransactionState → Prop}

/-- After the optional OwnerAdded, both methods use the same return to STOP. -/
theorem ownerChanged (hf : .shapella ≤ fork) (can : CanStore message s)
    (hd : message.data.size = 68) (hg : 121000 ≤ gas) (layout : EditLayout p 68 size)
    (ok : valid) (post : ∀ z, changed s z message.currentTarget message.caller message.data → effect z) :
    HoareG fork (Known (codeWith imm) message 0xe2e
      [flag,384#256,256#256,amount,id,314#256,sel] size (editMem p sum quorum)
      gas s ss .empty) (Result valid effect) := by
  cfg_to 0x2376
  refine runChanged hf can (by omega) (by simp) hd layout ?_
  intro z updated n g u low
  cfg_to 0x13b
  exact finish ok (post z updated)

-- Follow both logging branches at both free pointers and the two memory sizes.
set_option maxHeartbeats 3200000 in
theorem ownerEvent {x : U256} (hf : .shapella ≤ fork) (can : CanStore message s)
    (hd : message.data.size = 68) (hg : 125000 ≤ gas)
    (layout : (p = 480 ∧ size = 480) ∨ (p = 576 ∧ (size = 576 ∨ size = 608)))
    (ok : valid) (post : ∀ z, changed s z message.currentTarget message.caller message.data → effect z) :
    HoareG fork (Known (codeWith imm) message 0xdd3
      [flag,x,384#256,256#256,amount,id,314#256,sel] size (editMem p sum quorum)
      gas s ss .empty) (Result valid effect) := by
  cfg_to 0xddb
  by_cases emit : isZero flag = 0
  · rcases layout with ⟨rfl,rfl⟩ | ⟨rfl,rfl | rfl⟩
    all_goals
      unfold editMem w
      cfg_to 0xe2d
      refine emitThen (cost := 121000) (by validator_code) (by validator_code) can.1
        (by decide) (by decide) (by omega) ?_
      intro u g low
      simp only [Nat.reduceAdd]
      first
      | refine keepMem (ownerChanged (p := 480) (sum := sum) (quorum := quorum)
          hf can hd low (by unfold EditLayout; decide) ok post) ?_
      | refine keepMem (ownerChanged (p := 576) (sum := sum) (quorum := quorum)
          hf can hd low (by unfold EditLayout; decide) ok post) ?_
      exact fun _ mem => List.mem_cons_of_mem _ mem
  · cfg_to 0xe2e
    refine ownerChanged hf can hd (by omega) ?_ ok post
    unfold EditLayout
    omega

-- addOwner and setWeight reach the proxy test with one different scratch word.
set_option maxHeartbeats 1000000 in
theorem ownerEnd {pc : Nat} {stack : List U256}
    (hf : .shapella ≤ fork) (can : CanStore message s)
    (hd : message.data.size = 68) (hg : 130000 ≤ gas)
    (layout : (p = 480 ∧ size = 480) ∨ (p = 576 ∧ (size = 576 ∨ size = 608)))
    (src : (pc = 0xd91 ∧ ∃ x, stack = [message.caller.toU256,0,x,384#256,256#256,amount,id,314#256,sel]) ∨
      (pc = 0x216a ∧ stack = [message.caller.toU256,0,384#256,256#256,amount,id,314#256,sel]))
    (ok : valid) (post : ∀ z, changed s z message.currentTarget message.caller message.data → effect z) :
    HoareG fork (Known (codeWith imm) message pc stack size (editMem p sum quorum)
      gas s ss .empty) (Result valid effect) := by
  rcases src with ⟨rfl,x,rfl⟩ | ⟨rfl,rfl⟩
  all_goals
    cfg_to 0
    refine hashThen (cost := 126000) (Nat.le_trans (by decide) hf)
      (by validator_code) (by validator_code) (by omega) ?_
    intro hash u g low
    simp only [Nat.reduceAdd]
    cfg_to 0xdd3
    have same := (ReadsAs.refl s).recordAccountRead (EthLib.Base.toAddressMasked
      (bitwiseAnd 0xffffffffffffffffffffffffffffffffffffffff#256 message.caller.toU256))
    refine ownerEvent hf (canRead can same) hd (by omega) layout ok ?_
    intro z update
    unfold changed at update
    rw [read_eq same] at update
    exact post z (beforeRead same update)

end WeightedValidator.Config
