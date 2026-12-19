import WeightedValidator.Config

/-! Linked-list changes to a caller's configuration. -/

namespace WeightedValidator.Config

open EthLib.Base (Address U256)
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

def record (s : TransactionState) (self a : Address) (id : Nat) :=
  read s self (ownerSlot a (w id))

/-- The first predecessor on the path from the head, with the distance to it. -/
inductive Predecessor (s : TransactionState) (self a : Address) (id : Nat) :
    Nat → Nat → Nat → Prop where
  | here {x} : link (record s self a x) = id → Predecessor s self a id x x 0
  | next {x prev n} : link (record s self a x) ≠ id →
      Predecessor s self a id (link (record s self a x)) prev n →
      Predecessor s self a id x prev (n + 1)

def canRemove (h o : U256) :=
  total h ≠ 0 ∧ weight o ≠ 0 ∧ weight o < total h ∧ count h ≠ 0 ∧
  threshold h ≤ total h - weight o

/-- Removal need only search when the numerical checks pass and the owner is not first. -/
def Located (s : TransactionState) (self a : Address) (id prev n : Nat) :=
  let h := read s self (slot a 0)
  canRemove h (record s self a id) → firstOwner h ≠ id →
    Predecessor s self a id (firstOwner h) prev n

def relink (old : U256) (next : Nat) : U256 :=
  (old &&& 0xffffffffffffffffff0000000000000000000000000000000000000000ffffff#256) |||
    w (next * 2 ^ 24)

def removes (s z : TransactionState) (self a : Address) (id prev : Nat) : Prop :=
  let h := read s self (slot a 0)
  let o := record s self a id
  let k := ownerSlot a (w id)
  ∃ r t u,
    (if firstOwner h = id then ReadsAs r s else
      SlotUpdate s r self (ownerSlot a (w prev)) (relink (record s self a prev) (link o))) ∧
    SlotUpdate r t self (slot a 0) (header (read r self (slot a 0))
      (total h - weight o) (threshold h) (if firstOwner h = id then link o else firstOwner h)
      (count h - 1)) ∧
    SlotUpdate t u self k (owner (read t self k) 0 0 true) ∧ changed u z self a (removeData id)

end WeightedValidator.Config
