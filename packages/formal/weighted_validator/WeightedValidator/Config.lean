import WeightedValidator.Spec
import BytecodeLogic.StorageWrite

/-! The configuration ABI and Solidity storage layout. Each write specifies all reads,
including the unused high bytes of the packed records. -/

namespace WeightedValidator.Config

open EthLib.Base (Address U256 Fork)
open EthLib.Execution EthLib.Execution.Evm
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

def slot (account : Address) (index : U256) := keccak (wordBytes account.toU256 ++ wordBytes index)
def ownerSlot (account : Address) (id : U256) := slot account (keccak (wordBytes id ++ word 1))

def read (s : TransactionState) (self : Address) (key : U256) := s.getStorage self key.toBeBytes

def total (h : U256) := h.toNat % 2 ^ 24
def threshold (h : U256) := h.toNat / 2 ^ 24 % 2 ^ 24
def firstOwner (h : U256) := h.toNat / 2 ^ 48 % 2 ^ 160
def count (h : U256) := h.toNat / 2 ^ 208 % 2 ^ 16
def weight (o : U256) := o.toNat % 2 ^ 24
def link (o : U256) := o.toNat / 2 ^ 24 % 2 ^ 160
def removed (o : U256) := o.toNat / 2 ^ 184 % 256 ≠ 0

def header (old : U256) (sum quorum head len : Nat) : U256 :=
  (old &&& w ((2 ^ 32 - 1) * 2 ^ 224)) ||| w sum ||| w (quorum * 2 ^ 24) |||
    w (head * 2 ^ 48) ||| w (len * 2 ^ 208)

def owner (old : U256) (amount next : Nat) (mark : Bool) : U256 :=
  (old &&& w ((2 ^ 64 - 1) * 2 ^ 192)) ||| w amount ||| w (next * 2 ^ 24) |||
    w (mark.toNat * 2 ^ 184)

def advance (previous : U256) (call : ByteArray) :=
  keccak (wordBytes previous ++ wordBytes (keccak call))

/-- The order matters if two keys coincide. Each hash uses its own previous value. -/
def changed (s z : TransactionState) (self a : Address) (data : ByteArray) :=
  SlotUpdate s z self (slot a 2) (advance (read s self (slot a 2)) data)

def rekey (s z : TransactionState) (self a : Address) (data : ByteArray) :=
  SlotUpdate s z self (slot a 3) (advance (read s self (slot a 3)) data)

def thresholdData (q : Nat) := beBytes 4 0xd00c1862 ++ word q
def addData (id amount : Nat) := beBytes 4 0x6310492f ++ word id ++ word amount
def weightData (id amount : Nat) := beBytes 4 0xe35dd73d ++ word id ++ word amount
def removeData (id : Nat) := beBytes 4 0x173825d9 ++ word id

def canSetThreshold (h : U256) (q : Nat) := total h ≠ 0 ∧ 0 < q ∧ q ≤ total h

def setsThreshold (s z : TransactionState) (self a : Address) (q : Nat) : Prop :=
  let h := read s self (slot a 0)
  ∃ t u, SlotUpdate s t self (slot a 0) (header h (total h) q (firstOwner h) (count h)) ∧
    rekey t u self a (thresholdData q) ∧ changed u z self a (thresholdData q)

def canAdd (h o : U256) (a : Address) (id amount : Nat) :=
  total h ≠ 0 ∧ id ≠ a.toU256.toNat ∧ id ≠ 0 ∧ amount ≠ 0 ∧
  weight o = 0 ∧ ¬removed o ∧ count h < 256 ∧ total h + amount < 2 ^ 24

def adds (s z : TransactionState) (self a : Address) (id amount : Nat) : Prop :=
  let h := read s self (slot a 0)
  let k := ownerSlot a (w id)
  ∃ t u, SlotUpdate s t self k (owner (read s self k) amount (firstOwner h) false) ∧
    SlotUpdate t u self (slot a 0) (header (read t self (slot a 0))
      (total h + amount) (threshold h) id (count h + 1)) ∧
    changed u z self a (addData id amount)

def canSetWeight (h o : U256) (amount : Nat) :=
  total h ≠ 0 ∧ amount ≠ 0 ∧ weight o ≠ 0 ∧ weight o ≤ total h ∧
  total h - weight o + amount < 2 ^ 24 ∧ threshold h ≤ total h - weight o + amount

def setsWeight (s z : TransactionState) (self a : Address) (id amount : Nat) : Prop :=
  let h := read s self (slot a 0)
  let k := ownerSlot a (w id)
  let o := read s self k
  let data := weightData id amount
  ∃ t u v, SlotUpdate s t self (slot a 0) (header h (total h - weight o + amount)
      (threshold h) (firstOwner h) (count h)) ∧
    (if weight o < amount then rekey t u self a data else ReadsAs u t) ∧
    SlotUpdate u v self k (owner (read u self k) amount (link o) (decide (o.toNat / 2 ^ 184 % 256 ≠ 0))) ∧
    changed v z self a data

/-- A successful call at any gas must meet the guard and have exactly this effect.
With the stated budget the guard decides between success and REVERT. -/
def Decides {fork : Fork} (m : Message fork) (s : TransactionState) (u : Substate)
    (budget : Nat) (valid : Prop) (effect : TransactionState → Prop) : Prop :=
  (∀ e : Evm fork Nat, (processMessage fork m s u).map Subtype.val = .ok e →
    e.error = none → valid ∧ e.output = .empty ∧ effect e.state) ∧
  (budget ≤ m.gas → ∃ e : Evm fork Nat, (processMessage fork m s u).map Subtype.val = .ok e ∧
    ((¬valid ∧ e.error = some .revert) ∨ (valid ∧ e.error = none ∧ e.output = .empty ∧ effect e.state)))

end WeightedValidator.Config
