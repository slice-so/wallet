import WeightedValidator.Proofs.RemoveGuard

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

private theorem removedWord (x : U256) :
    bitwiseOr 24519928653854221733733552434404946937899825954937634816#256
      (bitwiseAnd 0xffffffffffffffff00ffffffffffffffffffffffffffffffffffffffffffffff#256
        (bitwiseOr 0#256 (bitwiseOr
          (bitwiseAnd x 0xffffffffffffffffff0000000000000000000000000000000000000000000000#256)
          0#256))) = owner x 0 0 true := by
  simp only [owner, w, Bool.toNat, bitwiseOr, bitwiseAnd, BitVec.zero_or, BitVec.or_zero,
    Nat.reducePow, Nat.reduceMul]
  rw [BitVec.and_comm _ (x &&& _), BitVec.and_assoc, BitVec.or_comm]
  rfl

private theorem smaller (old : U256) {sum q head len : Nat}
    (hs : sum < 2 ^ 24) (hq : q < 2 ^ 24) (hh : head < 2 ^ 160) :
    bitwiseOr (mul (w len) 411376139330301510538742295639337626245683966408394965837152256#256)
      (bitwiseOr
        (bitwiseAnd 0xffffffff0000ffffffffffffffffffffffffffffffffffffffffffffffffffff#256
          (mul (w head) 281474976710656#256))
        (bitwiseAnd 0xffffffff00000000000000000000000000000000000000000000ffffffffffff#256
          (bitwiseOr (mul 16777216#256 (w q))
            (bitwiseOr (bitwiseAnd old
              0xffffffffffffffffffffffffffffffffffffffffffffffffffff000000000000#256) (w sum))))) =
    header old sum q head len := by
  unfold bitwiseOr bitwiseAnd mul
  rw [BitVec.or_comm, BitVec.or_comm (_ &&& _), BitVec.and_comm _ (_ ||| _),
    BitVec.and_comm _ (_ * _), BitVec.or_comm (_ * _), BitVec.or_comm (old &&& _),
    BitVec.mul_comm (w head), BitVec.mul_comm (w len)]
  exact packHeader old hs hq hh

variable {h o : U256} {id head : Nat} {tail : List U256}
  {Q : Evm fork Nat → Prop}

/-- Locals retained between the two packed writes. -/
def removeStack (a : Address) (id : Nat) (tail : List U256) :=
  16777216#256 :: 96#256 :: 16777215#256 :: 0xffffffffffffffffffffffffffffffffffffffff#256 ::
    64#256 :: 32#256 :: 0 :: a.toU256 :: 384#256 :: 256#256 :: w id :: tail

-- Read-modify-write of the header preserves its unused high bytes.
set_option maxHeartbeats 2700000 in
theorem storeShrunk (hf : .shapella ≤ fork) (can : CanStore message s)
    (hh : head < 2 ^ 160) (hg : 370000 ≤ gas) (ht : tail.length ≤ 5)
    (next : ∀ t u g, 255000 ≤ g →
      SlotUpdate s t message.currentTarget (slot message.caller 0)
        (header (read s message.currentTarget (slot message.caller 0))
          (total h - weight o) (threshold h) head (count h - 1)) →
      HoareG fork (Known (codeWith imm) message 0x84b (removeStack message.caller id tail)
        480 (editMem 480 (w (total h - weight o)) (w (threshold h))) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x75c (384#256 :: 256#256 :: w id :: tail)
      480 (shrinkMem h o head) gas s ss .empty) Q := by
  unfold shrinkMem
  cfg_to 0x76f
  refine loadThen (cost := 367000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x84a
  have sum : total h - weight o < 2 ^ 24 := Nat.lt_of_le_of_lt (Nat.sub_le ..) (totalBound h)
  have hc : count h - 1 < 2 ^ 16 := Nat.lt_of_le_of_lt (Nat.sub_le ..) (countBound h)
  rw [mask24 sum, mask24 (thresholdBound h), mask160 hh, maskCount hc,
    smaller _ sum (thresholdBound h) hh]
  refine writeThen (cost := 255000) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine keepMem (next t u g' low' (beforeRead same update)) ?_
  intro f mem
  simp only [editMem, List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢
  grind

-- Store a cleared record with its removal byte set, including the nested slot calculation.
set_option maxHeartbeats 2600000 in
theorem storeMark {sum q : U256} (hf : .shapella ≤ fork) (can : CanStore message s)
    (hi : id < 2 ^ 160) (hg : 255000 ≤ gas) (ht : tail.length ≤ 5)
    (next : ∀ t u g, 130000 ≤ g →
      let k := ownerSlot message.caller (w id)
      SlotUpdate s t message.currentTarget k (owner (read s message.currentTarget k) 0 0 true) →
      HoareG fork (Known (codeWith imm) message 0x8f9
        (0 :: message.caller.toU256 :: 384#256 :: 256#256 :: w id :: tail)
        576 (editMem 576 sum q) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x84b (removeStack message.caller id tail)
      480 (editMem 480 sum q) gas s ss .empty) Q := by
  unfold removeStack editMem w
  cfg_to 0x87a
  rw [mask160 hi, ownerKey]
  refine loadThen (cost := 250000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x8f8
  rw [removedWord]
  refine writeThen (cost := 130000) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine keepMem (next t u g' low' (beforeRead same update)) ?_
  intro f mem
  simp only [editMem, List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢
  grind

end WeightedValidator.Config
