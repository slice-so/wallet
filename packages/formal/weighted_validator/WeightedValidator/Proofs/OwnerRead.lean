import WeightedValidator.Proofs.ConfigPack

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

theorem ownerKey (a : Address) (x : U256) :
    keccak (wordBytes a.toU256 ++ wordBytes (keccak (wordBytes x ++ wordBytes 1#256))) =
    ownerSlot a x := rfl

theorem weightBits (o : U256) : bitwiseAnd o 0xffffff#256 = w (weight o) := totalBits o

theorem linkBits (o : U256) :
    bitwiseAnd 0xffffffffffffffffffffffffffffffffffffffff#256 (div o 16777216#256) =
      w (link o) := by
  rw [slotMask _ (n := 160) (by decide), div, ite_eq_right (by decide), BitVec.toNat_ofNat,
    Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) o.isLt)]
  rfl

def markWord (o : U256) := w (decide (o.toNat / 2 ^ 184 % 256 ≠ 0)).toNat

theorem markBits (o : U256) :
    isZero (isZero (bitwiseAnd 255#256
      (div o 24519928653854221733733552434404946937899825954937634816#256))) = markWord o := by
  rw [slotMask _ (n := 8) (by decide), div, ite_eq_right (by decide), BitVec.toNat_ofNat,
    Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) o.isLt)]
  change isZero (isZero (w (o.toNat / 2 ^ 184 % 256))) = _
  rw [isZero_w (by omega)]
  by_cases h : o.toNat / 2 ^ 184 % 256 = 0
  · rw [ite_eq_left h]
    simp only [markWord, h]; rfl
  · rw [ite_eq_right h]
    unfold markWord
    rw [decide_eq_true h]
    rfl

def ownerMem (h o : U256) :=
  [(448, wordBytes (markWord o)), (416, wordBytes (w (link o))),
   (384, wordBytes (w (weight o))), (64, wordBytes 480#256),
   (352, wordBytes (w (count h))), (320, wordBytes (w (firstOwner h))),
   (288, wordBytes (w (threshold h))), (256, wordBytes (w (total h)))]

variable {h : U256} {id : Nat} {tail : List U256} {valid : Prop}
  {effect : TransactionState → Prop}

-- The three callers use different register orders for the same owner lookup.
set_option maxHeartbeats 6500000 in
theorem readOwner {pc dest : Nat} {arg cond : U256} {rest : List U256} {cost : Nat}
    (hi : id < 2 ^ 160) (hf : .shapella ≤ fork) (ht : tail.length ≤ 5)
    (hg : 4000 + cost ≤ gas)
    (layout :
      let o := read s message.currentTarget (ownerSlot message.caller (w id))
      (pc = 0xa5d ∧ dest = 0xae0 ∧ rest = arg :: w id :: tail ∧ cond = isZero (w (weight o))) ∨
      (pc = 0x1e87 ∧ dest = 0x1f07 ∧ rest = arg :: w id :: tail ∧ cond = sub 0 (w (weight o))) ∨
      (pc = 0x46f ∧ dest = 0x4f0 ∧ arg = 0 ∧ rest = w id :: tail ∧ cond = sub 0 (w (weight o))))
    {jump : U256} (hj : jump = if pc = 0xa5d then 0xb12#256 else
      if pc = 0x1e87 then 0x1f39#256 else 0x522#256)
    (next : ∀ t u g, cost ≤ g → ReadsAs t s →
      HoareG fork (Known (codeWith imm) message dest (jump :: cond :: 384#256 :: 256#256 :: rest)
        480 (ownerMem h (read s message.currentTarget (ownerSlot message.caller (w id))))
        g t u .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message pc (256#256 :: arg :: w id :: tail)
      384 (configMem h) gas s ss .empty) (Result valid effect) := by
  subst jump
  rcases layout with ⟨rfl,rfl,rfl,rfl⟩ | ⟨rfl,rfl,rfl,rfl⟩ | ⟨rfl,rfl,rfl,rfl,rfl⟩
  all_goals
    unfold configMem
    cfg_to 0
    rw [mask160 hi, ownerKey]
    refine loadThen (cost := 1000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
    intro r v g low same
    simp only [Nat.reduceAdd]
    cfg_to 0
    rw [weightBits, linkBits, markBits]
    refine Triple.consequence (next r v _ ?_ same) (fun _ h => h.mono ?_) (fun _ h => h)
    · omega
    intro f mem
    simp only [ownerMem, List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢
    grind

end WeightedValidator.Config
