import BytecodeLogic.StorageRead
import BytecodeLogic.StorageGas
import BytecodeLogic.Safe

/-! # SSTORE on known frames

The successful step preserves all reads outside its slot. A static frame, missing account
or insufficient stipend rules out every successful continuation.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256 Address)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts

variable {fork : Fork} {code : ByteArray} {message : Message fork} {pc size gas : Nat}
  {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
  {rd : ByteArray} {key new : U256} {rest : List U256}

/-- The observable reads after a write of one storage word. -/
structure SlotUpdate (before after : TransactionState) (a : Address) (k v : U256) : Prop where
  written : after.getStorage a (U256.toBeBytes k) = v
  other : ∀ b j, b ≠ a ∨ j ≠ U256.toBeBytes k →
    after.getStorage b j = before.getStorage b j
  accounts : ∀ b, after.getAccountOptional b = before.getAccountOptional b
  transient : ∀ b j, after.getTransientStorage b j = before.getTransientStorage b j
  codes : ∀ h, after.getCode h = before.getCode h

theorem storeGas_eq (fork : Fork) : storeGas fork = 22100 * storageGasScale fork := by
  unfold storeGas storageGasScale
  split <;> rfl

theorem storeGas_le (fork : Fork) : storeGas fork ≤ 110500 := by
  unfold storeGas
  split <;> decide

/-- SSTORE pays at most `storeGas`. -/
theorem sstore_knownG (hf : .berlin ≤ fork) (hlt : pc < code.size) (hb : code[pc] = 0x55)
    (hs : message.isStatic = false)
    (ha : (state.getAccountOptional message.currentTarget).isSome = true)
    (hg : storeGas fork ≤ gas) :
    ∃ st ss g, gas - storeGas fork ≤ g ∧ SlotUpdate state st message.currentTarget key new ∧
      Substate.logs ss = substate.logs ∧
      HoareG fork (Known code message pc (key :: new :: rest) size facts gas state substate rd)
        (Known code message (pc + 1) rest size facts g st ss rd) := by
  let cold := decide (U256.toBeBytes key ∉
    substate.accessedStorageKeys.getD message.currentTarget ∅)
  have cost := sstoreTotalCost_le hf
    (state.getStorageOriginal message.currentTarget (U256.toBeBytes key))
    (state.getStorage message.currentTarget (U256.toBeBytes key)) new cold
  have scale : 22100 * storageGasScale fork ≤ storeGas fork :=
    Nat.le_of_eq (storeGas_eq fork).symm
  have low : 22100 ≤ storeGas fork := by
    unfold storeGas
    split <;> decide
  obtain ⟨st, hset⟩ := State.TransactionState.exists_setStorage (U256.toBeBytes key) new
    (tx := state.recordStorageRead message.currentTarget (U256.toBeBytes key))
    (address := message.currentTarget) ha
  have rule := fun memory => sstoreG (gas := gas) (memory := memory) (rest := rest)
    (returnData := rd)
    (substate := substate) hf hlt hb hs (cold := cold) rfl
    (by unfold CALL_STIPEND; omega) (Nat.le_trans cost (Nat.le_trans scale hg)) hset
  let tx := state.recordStorageRead message.currentTarget (U256.toBeBytes key)
  refine ⟨st, ?ss, ?g, ?price, ⟨State.TransactionState.getStorage_setStorage_self hset,
    fun _ _ h => State.TransactionState.getStorage_setStorage_of_ne (tx := tx) hset h,
    fun _ => State.TransactionState.getAccountOptional_setStorage (tx := tx) hset,
    State.TransactionState.getTransientStorage_setStorage (tx := tx) hset,
    State.TransactionState.getCode_setStorage (tx := tx) hset⟩, ?logs, ?step⟩
  case step =>
    rintro e ⟨hat, sz, md, all⟩
    obtain ⟨z, hr, hz⟩ := rule e.memory e hat
    have hm := hz.2.2.2.2.2.1
    exact ⟨z, hr, by rw [hm]; exact hz, by rw [hm]; exact sz, md, by rw [hm]; exact all⟩
  · exact Nat.sub_le_sub_left (Nat.le_trans cost scale) _
  · rfl

/-- SSTORE cannot lead to success when the write is forbidden or gas is within the stipend. -/
theorem sstore_blocked {bound : Nat} {runner : MessageRunner fork Nat bound}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat} (hf : .istanbul ≤ fork)
    (hlt : pc < code.size) (hb : code[pc] = 0x55)
    (bad : message.isStatic = true ∨ state.getAccountOptional message.currentTarget = none ∨
      gas ≤ CALL_STIPEND)
    (hk : Known code message pc (key :: new :: rest) size facts gas state substate rd e) :
    Safe bound runner Q e := by
  have stuck : ∃ z, Reaches (StepG fork) e z ∧ Stuck z := by
    rcases bad with h | h | h
    · exact sstore_stuck hlt hb (.inl h) e hk.1
    · exact sstore_stuck hlt hb (.inr h) e hk.1
    · exact sstore_low_stuck hf hlt hb h e hk.1
  obtain ⟨z, hr, hz⟩ := stuck
  intro within last run ok
  exact False.elim (not_ok_of_reaches hr hz 0 e (by simp) within run ok)

/-- Replacing a low field leaves the quotient by its width unchanged. -/
theorem merge_storage_field {j l : Nat} (width : j + l = 256) (x : U256)
    {v : Nat} (hv : v < 2 ^ j) :
    (bitwiseOr (w v) (bitwiseAnd (w ((2 ^ l - 1) * 2 ^ j)) x)).toNat =
      x.toNat / 2 ^ j * 2 ^ j + v := by
  have hx := x.isLt
  have hj : 2 ^ j ≤ 2 ^ 256 := Nat.pow_le_pow_right (by decide) (by omega)
  have he : 2 ^ l * 2 ^ j = 2 ^ 256 := by rw [← Nat.pow_add, Nat.add_comm, width]
  have hq : x.toNat / 2 ^ j < 2 ^ l :=
    (Nat.div_lt_iff_lt_mul (by exact Nat.two_pow_pos j)).2 (by rw [he]; exact hx)
  have hm : (2 ^ l - 1) * 2 ^ j < 2 ^ 256 := by
    rw [Nat.sub_mul, he, Nat.one_mul]
    have := Nat.two_pow_pos j
    omega
  have high := and_high (Nat.mod_lt x.toNat (Nat.two_pow_pos j)) hq
  rw [Nat.mul_comm, Nat.div_add_mod] at high
  rw [bitwiseOr, bitwiseAnd, BitVec.toNat_or, BitVec.toNat_and, w_toNat hm,
    w_toNat (Nat.lt_of_lt_of_le hv hj), Nat.and_comm, high, Nat.or_comm,
    ← Nat.two_pow_add_eq_or_of_lt hv, Nat.mul_comm]

/-- MSTORE in an existing range costs three gas and keeps the size. -/
theorem scratchStoreGA {offset value : U256}
    (hlt : pc < code.size) (hb : code[pc] = 0x52)
    (room : offset.toNat + 32 ≤ size) (hg : 3 ≤ gas) :
    HoareGA fork (Known code message pc (offset :: value :: rest) size facts gas state substate rd)
      (Known code message (pc + 1) rest size
        ((offset.toNat, wordBytes value) :: keep offset.toNat 32 facts)
        (gas - 3) state substate rd) := by
  have he : extendMemory size [(offset, 32)] = ⟨0, 0⟩ := extendMemory_of_le room
  have step := mstore_knownGA (message := message) (state := state) (substate := substate)
    (returnData := rd) (rest := rest) (start := offset) (value := value) (size := size)
    (facts := facts) (gas := gas) hlt hb (by rw [he]; exact hg)
  rw [he] at step
  exact step

/-- The two prerequisites for a storage change, independent of gas. -/
def CanStore (message : Message fork) (state : TransactionState) : Prop :=
  message.isStatic = false ∧ (state.getAccountOptional message.currentTarget).isSome = true

/-- A forbidden write is stuck. Otherwise the continuation receives the new state. -/
theorem storeThen {cost : Nat} {Q : Evm fork Nat → Prop}
    (hf : .berlin ≤ fork) (hlt : pc < code.size) (hb : code[pc] = 0x55)
    (hg : storeGas fork + cost ≤ gas)
    (next : ∀ st ss g, cost ≤ g → message.isStatic = false →
      SlotUpdate state st message.currentTarget key new → Substate.logs ss = substate.logs →
      HoareG fork (Known code message (pc + 1) rest size facts g st ss rd) Q) :
    HoareG fork (Known code message pc (key :: new :: rest) size facts gas state substate rd)
      (fun e => (Stuck e ∧ ¬CanStore message state) ∨ Q e) := by
  by_cases h : CanStore message state
  · obtain ⟨st, ss, g, bound, hu, hl, hr⟩ :=
      sstore_knownG (key := key) (new := new) (rest := rest) (facts := facts)
        (rd := rd) (size := size) (gas := gas) (substate := substate)
        hf hlt hb h.1 h.2 (by omega)
    exact Triple.consequence (Triple.seq hr (next st ss g (by omega) h.1 hu hl))
      (fun _ a => a) (fun _ a => .inr a)
  · have bad : message.isStatic = true ∨
        state.getAccountOptional message.currentTarget = none := by
      unfold CanStore at h
      cases hs : message.isStatic <;> cases ha : state.getAccountOptional message.currentTarget <;>
        simp_all
    intro e hk
    obtain ⟨z, hr, hz⟩ := sstore_stuck hlt hb bad e hk.1
    exact ⟨z, hr, .inl ⟨hz, h⟩⟩

/-- At any gas, a monotone run either gets stuck or establishes the stated result. -/
theorem safe_of_store {bound : Nat} {runner : MessageRunner fork Nat bound}
    {Q R : Evm fork Nat → Prop} {e : Evm fork Nat} {stack : List U256} {extra : Nat}
    (h : HoareG fork (Known code message pc stack size facts (gas + extra) state substate rd)
      (fun z => (Stuck z ∧ ¬CanStore message state) ∨ R z))
    (post : ∀ z, R z → z.running = false ∧ Q z)
    (stable : ∀ k z, Q (addGas k z) → Q z)
    (hk : Known code message pc stack size facts gas state substate rd e) :
    Safe bound runner Q e := by
  obtain ⟨z, hr, hz | hz⟩ := h _ (Known.addGas hk)
  · intro within last run ok
    exact False.elim (not_ok_of_reaches hr hz.1 extra e rfl within run ok)
  · intro within last run ok
    obtain ⟨m, wm, rfl, hm⟩ := reaches_low hr extra e rfl within run ok
    obtain ⟨stop, hq⟩ := post _ hz
    exact Safe.of_stopped (by simpa using stop) (fun _ => stable extra m hq) wm last hm ok

end BytecodeLogic
