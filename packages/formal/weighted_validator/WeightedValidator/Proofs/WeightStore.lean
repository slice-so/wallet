import WeightedValidator.Proofs.OwnerEnd
import WeightedValidator.Proofs.OwnerStore
import WeightedValidator.Proofs.WeightGuard

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {h o : U256} {sum id amount : Nat} {tail : List U256}
  {Q : Evm fork Nat → Prop}

def reweightMem (p sum : Nat) (h o : U256) :=
  [(416, wordBytes (w (link o))), (448, wordBytes (markWord o))] ++
    editMem p (w sum) (w (threshold h))

-- The two incoming pointer sizes reflect whether _rekey ran.
set_option maxHeartbeats 5100000 in
theorem storeWeight {size p : Nat}
    (hf : .shapella ≤ fork) (can : CanStore message s)
    (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24) (hg : 255000 ≤ gas)
    (ht : tail.length ≤ 5) (layout : (p = 480 ∧ size = 480) ∨ (p = 576 ∧ size = 608))
    (next : ∀ t u g, 130000 ≤ g →
      let k := ownerSlot message.caller (w id)
      SlotUpdate s t message.currentTarget k
        (owner (read s message.currentTarget k) amount (link o)
          (decide (o.toNat / 2 ^ 184 % 256 ≠ 0))) →
      HoareG fork (Known (codeWith imm) message 0x216a
        (message.caller.toU256 :: 0 :: 384#256 :: 256#256 :: w amount :: w id :: tail)
        size (editMem p (w sum) (w (threshold h))) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x20a5
      (384#256 :: 256#256 :: w amount :: w id :: tail) size (reweightMem p sum h o) gas s ss .empty) Q := by
  rcases layout with ⟨rfl,rfl⟩ | ⟨rfl,rfl⟩
  all_goals
    simp only [reweightMem, editMem, List.cons_append, List.nil_append]
    cfg_to 0x20e4
    rw [mask160r hi, ownerKey]
    refine loadThen (cost := 250000) hf (by validator_code) (by validator_code) (by omega) ?_
    intro r v g low same
    simp only [Nat.reduceAdd]
    cfg_to 0x2169
    rw [mask24r hw, mask24 hw, mask160 (linkBound o), packWeight _ o hw]
    refine writeThen (cost := 130000) hf (by validator_code) (by validator_code)
      (canRead can same) (by omega) ?_
    intro t u g' low' update
    refine keepMem (next t u g' low' (beforeRead same update)) ?_
    intro f mem
    simp only [editMem, List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢
    grind

-- Store the new total, compare the old weight and rekey only on an increase.
set_option maxHeartbeats 3500000 in
theorem weightHeader (hf : .shapella ≤ fork) (can : CanStore message s)
    (hs : sum < 2 ^ 24) (hw : amount < 2 ^ 24) (hg : 508000 ≤ gas)
    (ht : tail.length ≤ 5) (hd : message.data.size = 68)
    (next : ∀ t a u g p size, 255000 ≤ g → ((p = 480 ∧ size = 480) ∨ (p = 576 ∧ size = 608)) →
      SlotUpdate s t message.currentTarget (slot message.caller 0)
        (header (read s message.currentTarget (slot message.caller 0))
          sum (threshold h) (firstOwner h) (count h)) →
      (if weight o < amount then rekey t a message.currentTarget message.caller message.data
       else ReadsAs a t) → CanStore message a →
      HoareG fork (Known (codeWith imm) message 0x20a5 (384#256 :: 256#256 :: w amount :: tail)
        size (reweightMem p sum h o) g a u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x1f9c (384#256 :: 256#256 :: w amount :: tail)
      480 (weightedMem h o sum) gas s ss .empty) Q := by
  unfold weightedMem
  cfg_to 0x1fb0
  refine loadThen (cost := 505000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x2090
  rw [mask24 hs, mask24 (thresholdBound h), mask160 (firstBound h), mask16 (countBound h)]
  have pack := packHeader (len := count h) (read s message.currentTarget (slot message.caller 0))
    hs (thresholdBound h) (firstBound h)
  simp only [Nat.reducePow, slot] at pack
  rw [pack]
  refine writeThen (cost := 390000) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  have written := beforeRead same update
  have ct := canWrite can written
  simp only [Nat.reduceAdd]
  cfg_to 0x209d
  have old := weightBound o
  rw [mask24 old, mask24r hw, greaterThan_w (by omega) (by omega)]
  by_cases raised : weight o < amount
  · rw [ite_eq_left raised]
    cfg_to 0x2851
    refine keepMem (runRekey (cost := 260000) (size := 608)
      (sum := w sum) (quorum := w (threshold h)) (kept := reweightMem 576 sum h o)
      (facts := reweightMem 480 sum h o) (p := 480) hf ct (by omega)
      (by simp; omega) hd (.inr ⟨rfl,rfl,rfl,_,_,rfl,rfl⟩) ?_) ?_
    · intro a b g'' low'' keyed
      cfg_to 0x20a5
      exact next t a b _ 576 608 (by omega) (.inr ⟨rfl,rfl⟩) written
        (by rw [ite_eq_left raised]; exact keyed) (canWrite ct keyed)
    · intro f mem
      simp only [reweightMem, editMem, List.cons_append, List.nil_append, List.mem_cons,
        List.mem_nil_iff, or_false] at mem ⊢
      grind
  · rw [ite_eq_right raised]
    cfg_to 0x20a5
    refine keepMem (next t t u _ 480 480 (by omega) (.inl ⟨rfl,rfl⟩) written
      (by rw [ite_eq_right raised]; exact ReadsAs.refl _) ct) ?_
    intro f mem
    simp only [reweightMem, editMem, List.cons_append, List.nil_append, List.mem_cons,
      List.mem_nil_iff, or_false] at mem ⊢
    grind

end WeightedValidator.Config
