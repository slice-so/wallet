import WeightedValidator.ConfigLists

/-! The two lifecycle calls take one dynamic bytes argument. Uninstallation follows
the links to the account sentinel and only deletes records on that path. -/

namespace WeightedValidator.Config

open EthLib.Base (Address U256)
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

def installData (payload : ByteArray) := beBytes 4 0x6d61fe70 ++ word 32 ++ encodeBytes payload
def uninstallData (payload : ByteArray) := beBytes 4 0x8a91b0e3 ++ word 32 ++ encodeBytes payload

/-- A finite list from the given id to the sentinel, with distinct physical owner slots. -/
inductive Chain (s : TransactionState) (self a : Address) : Nat → List Nat → Prop where
  | nil : Chain s self a a.toU256.toNat []
  | cons {x xs} : x ≠ a.toU256.toNat →
      (∀ j ∈ xs, (ownerSlot a (w j)).toBeBytes ≠ (ownerSlot a (w x)).toBeBytes) →
      Chain s self a (link (record s self a x)) xs → Chain s self a x (x :: xs)

def Linked (s : TransactionState) (self a : Address) (ids : List Nat) :=
  let h := read s self (slot a 0)
  total h ≠ 0 → Chain s self a (firstOwner h) ids

/-- Each deletion clears just the Solidity fields, preserving unused high bytes. -/
inductive Clears (self a : Address) (z : TransactionState) : TransactionState → List Nat → Prop where
  | nil {s t u} :
      SlotUpdate s t self (slot a 0) (header (read s self (slot a 0)) 0 0 0 0) →
      SlotUpdate t u self (slot a 2) 0 → SlotUpdate u z self (slot a 3) 0 →
      Clears self a z s []
  | cons {s t x xs} :
      SlotUpdate s t self (ownerSlot a (w x)) (owner (record s self a x) 0 0 false) →
      Clears self a z t xs → Clears self a z s (x :: xs)

def uninstalls (s z : TransactionState) (self a : Address) (ids : List Nat) :=
  if total (read s self (slot a 0)) = 0 then ReadsAs z s else Clears self a z s ids

end WeightedValidator.Config
