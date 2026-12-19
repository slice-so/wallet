import WeightedValidator.Proofs.RemoveGuard
import WeightedValidator.Proofs.AddGuard

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {h o : U256} {id x prev n cost : Nat} {tail : List U256}
  {Q : Evm fork Nat → Prop} {r : TransactionState}

theorem linkBitsRight (o : U256) :
    bitwiseAnd (div o 16777216#256) 0xffffffffffffffffffffffffffffffffffffffff#256 =
      w (link o) := (BitVec.and_comm ..).trans (linkBits o)

private theorem bypass (old : U256) (v : Nat) :
    bitwiseOr (mul (w v) 16777216#256)
      (bitwiseAnd 0xffffffffffffffffff0000000000000000000000000000000000000000ffffff#256 old) =
    relink old v := by
  unfold bitwiseOr bitwiseAnd relink mul
  rw [BitVec.or_comm, BitVec.and_comm, ← BitVec.ofNat_mul]

-- The equality test leads either to one more nested mapping read or to the predecessor write.
set_option maxRecDepth 8192 in
set_option maxHeartbeats 4100000 in
theorem findPrevious (hf : .shapella ≤ fork) (can : CanStore message s)
    (hi : id < 2 ^ 160) (ht : tail.length ≤ 5)
    (path : Predecessor s message.currentTarget message.caller id x prev n)
    (hx : x < 2 ^ 160) (same : ReadsAs r s) (hg : 120000 + 4000 * n + cost ≤ gas)
    (next : ∀ t u g, cost ≤ g →
      SlotUpdate s t message.currentTarget (ownerSlot message.caller (w prev))
        (relink (record s message.currentTarget message.caller prev) (link o)) →
      HoareG fork (Known (codeWith imm) message 0x75c (384#256 :: 256#256 :: w id :: tail)
        480 (shrinkMem h o (firstOwner h)) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x67c
      (w (link (record s message.currentTarget message.caller x)) :: w x ::
       384#256 :: 256#256 :: w id :: tail)
      480 (shrinkMem h o (firstOwner h)) gas r ss .empty) Q := by
  induction path generalizing r ss gas with
  | @here x found =>
    have hn := linkBound (record s message.currentTarget message.caller x)
    unfold shrinkMem
    cfg_to 0x6af
    rw [mask160 hi, mask160 hn, equal_w (by omega) (by omega), ite_eq_left found]
    cfg_to 0x729
    rw [mask160 hx, ownerKey]
    refine loadThen (cost := 115000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
    intro b c g low reads
    simp only [Nat.reduceAdd]
    cfg_to 0x75b
    rw [mask160r (linkBound o), read_eq same, bypass]
    refine writeThen (cost := cost) hf (by validator_code) (by validator_code)
      (canRead can (reads.trans same)) (by omega) ?_
    intro t u g' low' update
    refine keepMem (next t u g' low' (beforeRead (reads.trans same) update)) ?_
    exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)
  | @next x prev n more _ ih =>
    have hn := linkBound (record s message.currentTarget message.caller x)
    unfold shrinkMem
    cfg_to 0x6af
    rw [mask160 hi, mask160 hn, equal_w (by omega) (by omega), ite_eq_right more]
    cfg_to 0x6e0
    rw [mask160r hn, ownerKey]
    refine loadThen (cost := 120500 + 4000 * n + cost) hf
      (by validator_code) (by validator_code) (by omega) ?_
    intro b c g low reads
    simp only [Nat.reduceAdd]
    cfg_to 0x67c
    rw [linkBitsRight, read_eq same]
    refine keepMem (ih hn (reads.trans same) (by omega) next) ?_
    exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

-- The head branch updates memory alone. Otherwise the first lookup seeds the list induction.
set_option maxHeartbeats 2400000 in
theorem unlink (hf : .shapella ≤ fork) (can : CanStore message s)
    (hi : id < 2 ^ 160) (ht : tail.length ≤ 5)
    (loc : firstOwner h ≠ id → Predecessor s message.currentTarget message.caller id (firstOwner h) prev n)
    (same : ReadsAs r s) (hg : 125000 + 4000 * n + cost ≤ gas)
    (next : ∀ t u g, cost ≤ g → CanStore message t →
      (if firstOwner h = id then ReadsAs t s else
        SlotUpdate s t message.currentTarget (ownerSlot message.caller (w prev))
          (relink (record s message.currentTarget message.caller prev) (link o))) →
      HoareG fork (Known (codeWith imm) message 0x75c (384#256 :: 256#256 :: w id :: tail)
        480 (shrinkMem h o (if firstOwner h = id then link o else firstOwner h)) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x5de (384#256 :: 256#256 :: w id :: tail)
      480 (shrinkMem h o (firstOwner h)) gas r ss .empty) Q := by
  have hh := firstBound h
  unfold shrinkMem
  cfg_to 0x615
  rw [mask160 hi, mask160 hh]
  have subtest : sub (w (firstOwner h)) (w id) = 0 ↔ firstOwner h = id := by
    rw [different (by omega), w_toNat (by omega)]
  by_cases head : firstOwner h = id
  · have eq := subtest.mpr head
    cfg_to 0x75c
    rw [mask160 (linkBound o)]
    simp only [head, ite_true] at next
    exact next r ss _ (by omega) (canRead can same) same
  · have ne := mt subtest.mp head
    cfg_to 0x670
    rw [mask160r hh, ownerKey]
    refine loadThen (cost := 121000 + 4000 * n + cost) hf
      (by validator_code) (by validator_code) (by omega) ?_
    intro b c g low reads
    simp only [Nat.reduceAdd]
    cfg_to 0x67c
    rw [linkBitsRight, read_eq same]
    simp only [head, ite_false] at next
    refine keepMem (findPrevious (h := h) (o := o) (cost := cost) hf can hi ht (loc head)
      hh (reads.trans same) (by omega) ?_) ?_
    · exact fun t u g' low' hu => next t u g' low' (canWrite can hu) hu
    · exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

end WeightedValidator.Config
