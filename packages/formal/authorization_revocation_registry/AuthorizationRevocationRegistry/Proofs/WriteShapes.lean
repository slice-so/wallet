import AuthorizationRevocationRegistry.Proofs.Steps
import BytecodeLogic.StorageWrite
import BytecodeLogic.Logs
import BytecodeLogic.SlotWords

/-! # The two mapping hashes, packed byte and revocation event
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 Address)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState} {ss : Substate}
  {gas size p issuer id : Nat} {rd : ByteArray} {x y z : U256}

/-- A write following read-only work has the same effect relative to the starting state. -/
theorem registryWrite {st after : TransactionState} {registry : Address} {slot : Nat}
    {value : U256} (hr : ReadsAs st state)
    (hu : SlotUpdate st after registry (w slot) value) :
    Writes state after registry slot value.toNat := by
  refine ⟨congrArg BitVec.toNat hu.written, ?_, ?_, ?_, ?_⟩
  · intro a k h
    exact (hu.other a k h).trans ((hr.1 a (by simp)).2.1 k)
  · intro a
    exact (hu.accounts a).trans (hr.1 a (by simp)).1
  · intro a k
    exact (hu.transient a k).trans ((hr.1 a (by simp)).2.2 k)
  · intro h
    exact (hu.codes h).trans (hr.2 h)

/-- The packed byte written by the revocation path. -/
def revokeWord (old : U256) : U256 :=
  bitwiseOr (w 1) (bitwiseAnd (w ((2 ^ 248 - 1) * 2 ^ 8)) old)

/-- Only the bottom byte changes. -/
theorem revokeWord_value (old : U256) :
    (revokeWord old).toNat = old.toNat / 256 * 256 + 1 :=
  merge_storage_field (j := 8) (l := 248) (v := 1) rfl old (by decide)

/- The two hashes read adjacent words from the scratch space. -/
set_option maxHeartbeats 2000000 in
/-- Build the nested mapping slot and retain the free pointer. -/
theorem revokeSlotRun (hfork : .shapella ≤ fork) (hg : 200 ≤ gas) (hi : issuer < 2 ^ 160)
    (hid : id < 2 ^ 256) (hs : 96 ≤ size) {tail : List U256} (ht : tail.length ≤ 8) :
    HoareGA fork (Known CODE message 0x655 (w id :: w issuer :: tail)
      size [(64, wordBytes (w p))] gas state ss rd)
      (Known CODE message 0x685
        (w (revokedSlot issuer id) :: w (revokedSlot issuer id) :: w 64 :: 0 ::
          w issuer :: w id :: w issuer :: tail)
        size [(64, wordBytes (w p))] (gas - 153) state ss rd) := by
  have mask : bitwiseAnd (w issuer) (w (2 ^ 160 - 1)) = w issuer := by
    rw [slotMaskRight _ (n := 160) (by decide), w_toNat (by omega), Nat.mod_eq_of_lt hi]
  ggo []
  rw [mask]
  refine Triple.seq (scratchStoreGA (offset := 0)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 32 ≤ size; omega) (by omega)) ?_
  evm_tidyK
  ggo []
  refine Triple.seq (scratchStoreGA (offset := 32)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 64 ≤ size; omega) (by omega)) ?_
  evm_tidyK
  ggo []
  refine Triple.seq (scratchStoreGA (offset := 0)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 32 ≤ size; omega) (by omega)) ?_
  evm_tidyK
  ggo []
  refine Triple.seq (scratchStoreGA (offset := 32)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 64 ≤ size; omega) (by omega)) ?_
  evm_tidyK
  ggo []
  have key : keccak (wordBytes (w id) ++ wordBytes (keccak
      (wordBytes (w issuer) ++ wordBytes 0))) = w (revokedSlot issuer id) := by
    rw [wordBytes_w hid, wordBytes_w (n := issuer) (by omega),
      wordBytes_toNat (0 : U256), wordBytes_toNat]
    apply BitVec.eq_of_toNat_eq
    unfold revokedSlot
    rw [w_toNat (BitVec.isLt _)]
    rfl
  rw [key]
  exact Triple.of_imp fun _ h => Known.weaken_facts h (by simp)

/-- The suffix common to both revocation calls emits LOG3 and drops the arguments. -/
theorem revokeEmit (hs : message.isStatic = false) (hg : 1530 ≤ gas)
    {tail : List U256} (ht : tail.length ≤ 8) :
    HoareGA fork (Known CODE message 0x6ad
      (w 64 :: 0 :: w issuer :: w id :: w issuer :: tail)
      size [(64, wordBytes (w p))] gas state ss rd)
      (fun e => ∃ ss' : Substate,
        ss'.logs = ss.logs.push (revokedLog message.currentTarget issuer id) ∧
        Known CODE message 0x6d6 tail size [(64, wordBytes (w p))] (gas - 1522) state ss' rd
          e) := by
  ggo []
  refine' Triple.seq (log_knownGA (data := .empty) (n := 3) (byte := 0xa3)
    (topics := [w REVOKED_TOPIC, w issuer, w id]) (rest := w id :: w issuer :: tail)
    rfl ?lt ?op rfl hs (.inl ⟨rfl, rfl⟩) ?cost) ?next
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case cost => change 1500 ≤ gas - 18; omega
  rw [show logCost (3 : Fin 5).val 0 = 1500 by decide]
  evm_tidyK
  gstep
  gstep
  exact Triple.of_imp fun _ h => ⟨_, rfl, h⟩

end AuthorizationRevocationRegistry
