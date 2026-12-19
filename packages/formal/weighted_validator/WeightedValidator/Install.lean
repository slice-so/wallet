import WeightedValidator.Lifecycle

/-! The installation payload, admissible inputs and ordered storage updates.
Each pair gives an owner id and its weight in the original array order. -/

namespace WeightedValidator.Config.Install

open EthLib.Base (Address U256)
open EthLib.Execution.State (TransactionState)
open BytecodeLogic

abbrev Pair := Nat × Nat

/-- Cross-mapping storage separation for a nonempty installation. Repeated owner
keys are allowed here and checked by the owner loop. -/
def Separated (a : Address) (xs : List Pair) :=
  0 < xs.length →
    (slot a 0).toBeBytes ≠ (slot a 2).toBeBytes ∧ (slot a 0).toBeBytes ≠ (slot a 3).toBeBytes ∧
    ∀ y ∈ xs, (slot a 0).toBeBytes ≠ (ownerSlot a (w y.1)).toBeBytes ∧
      (ownerSlot a (w y.1)).toBeBytes ≠ (slot a 2).toBeBytes ∧
      (ownerSlot a (w y.1)).toBeBytes ≠ (slot a 3).toBeBytes

def Valid (s : TransactionState) (self a : Address) : List Pair → Prop
  | [] => True
  | (x,v) :: xs =>
    x < 2 ^ 160 ∧ v < 2 ^ 24 ∧ x ≠ a.toU256.toNat ∧ x ≠ 0 ∧ v ≠ 0 ∧
    weight (record s self a x) = 0 ∧ ¬removed (record s self a x) ∧
    (slot a 0).toBeBytes ≠ (ownerSlot a (w x)).toBeBytes ∧
    (∀ y ∈ xs, (ownerSlot a (w y.1)).toBeBytes ≠ (ownerSlot a (w x)).toBeBytes) ∧
    Valid s self a xs

def Ready (s : TransactionState) (self a : Address) (xs : List Pair) (target : Nat) :=
  total (read s self (slot a 0)) = 0 ∧ 0 < xs.length ∧ xs.length ≤ 256 ∧
  0 < target ∧ target ≤ (xs.map Prod.snd).sum ∧ (xs.map Prod.snd).sum < 2 ^ 24 ∧
  Valid s self a xs ∧
  (slot a 0).toBeBytes ≠ (slot a 2).toBeBytes ∧ (slot a 0).toBeBytes ≠ (slot a 3).toBeBytes ∧
  ∀ y ∈ xs, (ownerSlot a (w y.1)).toBeBytes ≠ (slot a 2).toBeBytes ∧
            (ownerSlot a (w y.1)).toBeBytes ≠ (slot a 3).toBeBytes

def putHead (h : U256) (id : Nat) :=
  (h &&& 0xffffffffffff0000000000000000000000000000000000000000ffffffffffff#256) |||
    w (id * 2 ^ 48)

def putTotal (h : U256) (amount : Nat) :=
  (h &&& 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffff000000#256) |||
    w (total h + amount)

def steps (s z : TransactionState) (self a : Address) (id amount : Nat) :=
  let h := read s self (slot a 0)
  ∃ t, SlotUpdate s t self (ownerSlot a (w id))
      (owner (record s self a id) amount (firstOwner h) false) ∧
    SlotUpdate t z self (slot a 0) (putTotal (putHead h id) amount)

inductive Pushes (self a : Address) : TransactionState → TransactionState → List Pair → Prop where
  | nil {r} : Pushes self a r r []
  | cons {r t z x v xs} : steps r t self a x v → Pushes self a t z xs →
      Pushes self a r z ((x,v) :: xs)

def confirm (h : U256) (target n : Nat) :=
  (h &&& 0xffffffff0000ffffffffffffffffffffffffffffffffffffffff000000ffffff#256) |||
    w (target * 2 ^ 24) ||| w (n * 2 ^ 208)

def fills (s z : TransactionState) (self a : Address) (xs : List Pair) (target : Nat) (digest : U256) :=
  ∃ t u v r, SlotUpdate s t self (slot a 2) digest ∧ SlotUpdate t u self (slot a 3) digest ∧
    SlotUpdate u v self (slot a 0) (putHead (read u self (slot a 0)) a.toU256.toNat) ∧
    Pushes self a v r xs ∧ total (read r self (slot a 0)) = (xs.map Prod.snd).sum ∧
    SlotUpdate r z self (slot a 0) (confirm (read r self (slot a 0)) target xs.length)

end WeightedValidator.Config.Install
