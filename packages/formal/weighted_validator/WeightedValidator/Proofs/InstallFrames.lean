import WeightedValidator.Install
import BytecodeLogic.Writes
import BytecodeLogic.Copies
import WeightedValidator.Proofs.ClearLoop
import WeightedValidator.Proofs.OwnerStore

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

/-- The allocated arrays end at or below the free pointer. Their contents are
preserved by writes to scratch space, the free pointer, or newly allocated records. -/
def Arrays (n p : Nat) (facts : List (Nat × ByteArray)) :=
  (128,wordBytes (w n)) ∈ facts ∧ (160 + 32 * n,wordBytes (w n)) ∈ facts ∧
  ∀ f ∈ facts, 128 ≤ f.1 ∧ f.1 + f.2.size ≤ p

def Element (n i id amount : Nat) (facts : List (Nat × ByteArray)) :=
  (128 + (32 + 32 * i),wordBytes (w id)) ∈ facts ∧
  (160 + 32 * n + (32 + 32 * i),wordBytes (w amount)) ∈ facts

def frame (i n : Nat) (flag key salt q : U256) (tail : List U256) :=
  w i :: flag :: key :: salt :: q :: w (160 + 32 * n) :: 128#256 :: tail

theorem keepLow {a b : Nat} (data : Arrays n p facts) (ha : a + b ≤ 128) :
    keep a b facts = facts :=
  keep_all_apart fun f mem => .inr (Nat.le_trans ha (data.2.2 f mem).1)

theorem keepHigh {a b : Nat} (data : Arrays n p facts) (ha : p ≤ a) :
    keep a b facts = facts :=
  keep_all_apart fun f mem => .inl (Nat.le_trans (data.2.2 f mem).2 ha)

theorem store {pc a : Nat} {v : U256}
    (hlt : pc < (codeWith imm).size) (hb : (codeWith imm)[pc] = 0x52)
    (bound : size ≤ 131072) (ha : a + 32 ≤ 131072) (hg : 50000 + cost ≤ gas)
    (next : ∀ t g, size ≤ t → a + 32 ≤ t → t ≤ 131072 → cost ≤ g →
      HoareG fork (Known (codeWith imm) message (pc + 1) tail t
        ((a,wordBytes v) :: keep a 32 facts) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message pc (w a :: v :: tail)
      size facts gas s ss .empty) Q := by
  have limit := memSize_lt bound ha (by decide)
  have spent := growth_le limit
  have enough : memoryGasCost 131072 ≤ 49000 := by decide
  refine Triple.seq (mstore_wGA (by omega) hlt hb (by omega)).toG ?_
  exact next _ _ (le_memSize ..) (le_memSize' ..) limit (by omega)

theorem load {pc a : Nat} {v : U256}
    (hlt : pc < (codeWith imm).size) (hb : (codeWith imm)[pc] = 0x51)
    (ha : a < 2 ^ 256) (mem : (a,wordBytes v) ∈ facts) (hg : 3 ≤ gas) :
    HoareG fork (Known (codeWith imm) message pc (w a :: tail) size facts gas s ss .empty)
      (Known (codeWith imm) message (pc + 1) (v :: tail) size facts (gas - 3) s ss .empty) :=
  (mload_wGA ha hlt hb mem hg).toG

theorem index (base i : Nat) :
    add (add 32#256 (mul 32#256 (w i))) (w base) = w (base + (32 + 32 * i)) := by
  rw [show mul 32#256 (w i) = w (32 * i) from (BitVec.ofNat_mul ..).symm,
    add_w 32, add_w,Nat.add_comm _ base]

theorem callerMask (a : Address) :
    bitwiseAnd 0xffffffffffffffffffffffffffffffffffffffff#256 a.toU256 = a.toU256 := by
  simpa [w] using mask160 (address_lt a)

theorem ltStep (hi : i < n) (hn : n ≤ 256) :
    lessThan (w i) (w n) = 1 := by rw [lessThan_w (by omega) (by omega),ite_eq_left hi]

theorem small (hn : n ≤ 256) : 160 + 32 * n < 2 ^ 256 := by omega

end WeightedValidator.Config.Install
