import WeightedValidator.Proofs.InstallStep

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

theorem newWeight (old : U256) (next : Nat) (hw : amount < 2 ^ 24) :
    weight (owner old amount next false) = amount := by
  have eq : w (weight (owner old amount next false)) = w amount := by
    have pad : w ((2 ^ 64 - 1) * 2 ^ 192) &&& 0xffffff#256 = 0#256 := by decide
    have zero : bitwiseAnd (w (next * 2 ^ 24)) 0xffffff#256 = 0 := by
      rw [slotMaskRight _ (n := 24) (by decide),BitVec.toNat_ofNat]
      rw [Nat.mod_mod_of_dvd _ (show 2 ^ 24 ∣ 2 ^ 256 by decide)]
      rw [Nat.mod_eq_zero_of_dvd (Nat.dvd_mul_left _ _)]
      rfl
    change w (next * 2 ^ 24) &&& 0xffffff#256 = 0#256 at zero
    rw [← weightBits,owner,bitwiseAnd]
    simp only [BitVec.and_or_distrib_right, BitVec.and_assoc, pad, zero,
      show w (false.toNat * 2 ^ 184) = 0#256 by rfl, BitVec.and_zero,
      BitVec.zero_or, BitVec.or_zero]
    exact mask24r hw
  have e := congrArg BitVec.toNat eq
  rwa [w_toNat (Nat.lt_trans (weightBound _) (by decide)),
    w_toNat (Nat.lt_trans hw (by decide))] at e

theorem unusedOfValid {xs : List Pair} {self a : Address} (good : Valid s self a xs) :
    ∀ y ∈ xs, weight (record s self a y.1) = 0 := by
  induction xs with
  | nil => simp
  | cons pair xs ih =>
    obtain ⟨x,v⟩ := pair
    intro y mem
    rcases List.mem_cons.mp mem with rfl | m
    · exact good.2.2.2.2.2.1
    · exact ih good.2.2.2.2.2.2.2.2.2 y m

/-- A later element at the same physical key would have read a positive weight. -/
theorem unique {xs : List Pair} {self a : Address} {t : TransactionState}
    (good : Valid t self a xs) (push : steps s t self a id amount)
    (hw : amount < 2 ^ 24) (pos : amount ≠ 0)
    (distinct : (slot a 0).toBeBytes ≠ (ownerSlot a (w id)).toBeBytes) :
    ∀ y ∈ xs, (ownerSlot a (w y.1)).toBeBytes ≠ (ownerSlot a (w id)).toBeBytes := by
  obtain ⟨u,put,link⟩ := push
  intro y m eq
  have h := unusedOfValid good y m
  unfold record read at h
  rw [eq,link.other _ _ (.inr (Ne.symm distinct)),put.written,newWeight _ _ hw] at h
  exact pos h

end WeightedValidator.Config.Install
