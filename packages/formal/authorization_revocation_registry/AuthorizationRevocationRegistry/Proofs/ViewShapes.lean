import AuthorizationRevocationRegistry.Proofs.Steps
import BytecodeLogic.SlotWords
import BytecodeLogic.StorageRead

/-!
# Frames and decoder tests of the storage views

The size test uses the signed difference computed by the decoder, even for large call data.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {gas : Nat}

def viewStart (message : Message fork) (state : TransactionState) (substate : Substate)
    (gas pc sel : Nat) :=
  Known CODE message pc [w sel] 96 [(64, wordBytes (w 128))] gas state substate .empty

def viewResult (state : TransactionState) (substate : Substate) (out : ByteArray)
    (evm : Evm fork Nat) : Prop :=
  evm.running = false ∧ evm.error = none ∧ evm.output = out ∧ ReadsAs evm.state state ∧
    evm.substate.logs = substate.logs

def viewSizeTest (data : ByteArray) (n : Nat) : U256 :=
  isZero (signedLessThan (sub (w data.size) (w 4)) (w n))

theorem viewSizeFails {data : ByteArray} {n : Nat} (h : viewSizeTest data n ≠ 1) :
    viewSizeTest data n = 0 := by
  unfold viewSizeTest signedLessThan at *
  split <;> simp_all [isZero]

theorem viewSizeEnough {data : ByteArray} {n : Nat} (hn : n < 2 ^ 255)
    (hs : 4 ≤ data.size) (h : viewSizeTest data n = 1) : 4 + n ≤ data.size := by
  by_cases hsmall : 4 + n ≤ data.size
  · exact hsmall
  unfold viewSizeTest at h
  rw [sub_w (by omega) hs, slt_w (by omega) hn, ite_eq_left (by omega)] at h
  contradiction

theorem viewAddress (data : ByteArray) :
    equal (loadWord data 4 32) (bitwiseAnd (loadWord data 4 32) (w (2 ^ 160 - 1))) =
      if argument data 0 < 2 ^ 160 then 1 else 0 := by
  have hb := beAt32_lt data 4
  rw [loadWord_eq, slotMaskRight _ (n := 160) (by decide), w_toNat hb,
    equal_w hb (by omega)]
  change _ = if beAt data 4 32 < 2 ^ 160 then 1 else 0
  split <;> split <;> first | rfl | omega

end AuthorizationRevocationRegistry
