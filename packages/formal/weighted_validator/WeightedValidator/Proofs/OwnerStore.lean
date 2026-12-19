import WeightedValidator.Proofs.OwnerRead
import WeightedValidator.Proofs.ConfigHash

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

private theorem packOwner (old : U256) {amount next : Nat}
    (hw : amount < 2 ^ 24) (hn : next < 2 ^ 160) (flag : Bool) :
    bitwiseOr
      (bitwiseAnd
        (bitwiseOr
          (bitwiseOr (w amount)
            (bitwiseAnd old 0xffffffffffffffffff0000000000000000000000000000000000000000000000#256))
          (mul 16777216#256 (w next)))
        0xffffffffffffffff00ffffffffffffffffffffffffffffffffffffffffffffff#256)
      (w (flag.toNat * 2 ^ 184)) = owner old amount next flag := by
  simp only [bitwiseOr, bitwiseAnd, BitVec.and_or_distrib_right, BitVec.and_assoc, BitVec.reduceAnd]
  rw [mulField, kept (n := 184) (x := amount) (by omega) (by decide) (by decide),
    kept (n := 184) (x := next * 16777216) (by omega) (by decide) (by decide),
    BitVec.or_comm (w amount)]
  rfl

theorem packNew (old : U256) {amount next : Nat}
    (hw : amount < 2 ^ 24) (hn : next < 2 ^ 160) :
    bitwiseOr
      (bitwiseAnd
        (bitwiseOr
          (bitwiseOr (w amount)
            (bitwiseAnd old 0xffffffffffffffffff0000000000000000000000000000000000000000000000#256))
          (mul 16777216#256 (w next)))
        0xffffffffffffffff00ffffffffffffffffffffffffffffffffffffffffffffff#256)
      0#256 = owner old amount next false := packOwner old hw hn false

theorem packWeight (old o : U256) {amount : Nat} (hw : amount < 2 ^ 24) :
    bitwiseOr
      (bitwiseAnd
        (bitwiseOr
          (bitwiseOr (w amount)
            (bitwiseAnd old 0xffffffffffffffffff0000000000000000000000000000000000000000000000#256))
          (mul 16777216#256 (w (link o))))
        0xffffffffffffffff00ffffffffffffffffffffffffffffffffffffffffffffff#256)
      (mul 24519928653854221733733552434404946937899825954937634816#256
        (isZero (isZero (markWord o)))) =
    owner old amount (link o) (decide (o.toNat / 2 ^ 184 % 256 ≠ 0)) := by
  unfold markWord
  cases decide (o.toNat / 2 ^ 184 % 256 ≠ 0)
  · exact packOwner old hw (linkBound o) false
  · exact packOwner old hw (linkBound o) true

def growingMem (h : U256) :=
  [(64, wordBytes 576#256), (256, wordBytes (w (total h))),
    (288, wordBytes (w (threshold h))), (352, wordBytes (w (count h)))]

-- Allocation, the nested owner slot and the packed write span the whole assignment.
set_option maxHeartbeats 3200000 in
theorem storeNew {id amount : Nat} {h o : U256} {Q : Evm fork Nat → Prop} {tail : List U256}
    (hf : .shapella ≤ fork) (can : CanStore message s)
    (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24) (hg : 384000 ≤ gas) (ht : tail.length ≤ 5)
    (next : ∀ t u g, 269000 ≤ g →
      let k := ownerSlot message.caller (w id)
      SlotUpdate s t message.currentTarget k
        (owner (read s message.currentTarget k) amount (firstOwner h) false) →
      HoareG fork (Known (codeWith imm) message 0xc6c
        (w id :: 320#256 :: 384#256 :: 256#256 :: w amount :: w id :: tail)
        576 (growingMem h) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xb91
      (384#256 :: 256#256 :: w amount :: w id :: tail) 480 (ownerMem h o) gas s ss .empty) Q := by
  unfold ownerMem
  cfg_to 0xbea
  rw [mask160 hi, ownerKey]
  refine loadThen (cost := 381000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0xc6b
  rw [mask24r hw, mask24 hw, mask160 (firstBound h), mask160 (firstBound h),
    packNew _ hw (firstBound h)]
  refine writeThen (cost := 269000) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine Triple.consequence (next t u g' low' (beforeRead same update)) ?_ (fun _ h => h)
  intro e he
  exact he.mono (by intro f mem; simp only [growingMem, List.mem_cons,
    List.mem_nil_iff, or_false] at mem ⊢; grind)

end WeightedValidator.Config
