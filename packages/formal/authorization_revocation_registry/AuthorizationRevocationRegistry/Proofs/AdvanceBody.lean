import AuthorizationRevocationRegistry.Proofs.WriteShapes

/-! # The checked epoch increment, storage update, event and return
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

private def epochBranch (m : Message fork) (s : TransactionState) (u : Substate) (g : Nat) :=
  let slot := epochSlot m.caller.toU256.toNat
  let n := epochOf s m.currentTarget m.caller.toU256.toNat
  Known CODE m 0x94c [w 0x979, sub (w n) (w (2 ^ 64 - 1)), w n, 0, w n, w 0x2cc, 0,
    w slot, 0, w 0xc8, w ADVANCE_EPOCH_SELECTOR] 96 [(64, wordBytes (w 128))] g
    (s.recordStorageRead m.currentTarget (slotKey slot)) (accessSlot m u (w slot)) .empty

-- Stepping to the checked increment accounts for the first cold read.
set_option maxHeartbeats 1500000 in
private theorem epochStart (hf : .shapella ≤ fork) (hg : 9500 + storeGas fork ≤ gas) :
    HoareGA fork (Known CODE message 0xe6 [w ADVANCE_EPOCH_SELECTOR]
      96 [(64, wordBytes (w 128))] gas state ss .empty)
      (fun e => ∃ g, 7100 + storeGas fork ≤ g ∧ epochBranch message state ss g e) := by
  ggo []
  have key : keccak (wordBytes message.caller.toU256 ++ wordBytes 1#256) =
      w (epochSlot message.caller.toU256.toNat) := by
    apply BitVec.eq_of_toNat_eq
    unfold epochSlot
    rw [w_toNat (BitVec.isLt _), wordBytes_toNat, wordBytes_toNat]
    rfl
  rw [key]
  refine slotReadThen (cost := 7200 + storeGas fork) (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro g h
  evm_tidyK
  repeat gstep
  rw [slotMaskRight _ (n := 64) (by decide), slotMask _ (n := 64) (by decide),
    w_toNat (by omega), Nat.mod_mod]
  exact Triple.of_imp fun _ hk => ⟨g - 53, by omega, Known.weaken_facts hk (by simp)⟩

private theorem epochNe {n : Nat} (h : n < 2 ^ 64 - 1) :
    sub (w n) (w (2 ^ 64 - 1)) ≠ 0 := by
  intro eq
  have he := congrArg BitVec.toNat eq
  rw [sub, BitVec.toNat_sub, w_toNat (n := n) (by omega), w_toNat (n := 2 ^ 64 - 1) (by decide),
    show (0 : U256).toNat = 0 by rfl] at he
  omega

-- The checked addition and packed assignment reduce the exponent to zero.
set_option maxHeartbeats 2000000 in
private theorem epochPack {n slot : Nat} (hf : .shapella ≤ fork)
    (hg : 7100 + storeGas fork ≤ gas)
    (hn : n < 2 ^ 64 - 1) :
    HoareGA fork (Known CODE message 0x94c
      [w 0x979, sub (w n) (w (2 ^ 64 - 1)), w n, 0, w n, w 0x2cc, 0,
        w slot, 0, w 0xc8, w ADVANCE_EPOCH_SELECTOR] 96 [(64, wordBytes (w 128))]
      gas state ss .empty) (fun e =>
      ∃ (g : Nat) (v : U256), 2000 + storeGas fork ≤ g ∧
        v.toNat = slotWord state message.currentTarget slot / 2 ^ 64 * 2 ^ 64 + (n + 1) ∧
        Known CODE message 0x2ee
          [w slot, v, w (n + 1), w (n + 1), 0, w 0xc8, w ADVANCE_EPOCH_SELECTOR]
          96 [(64, wordBytes 128#256)] g
          (state.recordStorageRead message.currentTarget (slotKey slot))
          (accessSlot message ss (w slot)) .empty e) := by
  have nz := epochNe hn
  ggo []
  refine slotReadThen (cost := 4500 + storeGas fork) (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro g h
  evm_tidyK
  ggo []
  refine Triple.seq (Known.of_atGA fun _ => expGA
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [show exponentBytes 0 = 0 by decide, Nat.mul_zero]; change 10 ≤ g - 24; omega)) ?_
  rw [show exponentBytes 0 = 0 by decide, Nat.mul_zero, Nat.add_zero,
    show GasCosts.OPCODE_EXP_BASE = 10 by rfl, show Evm.exp 256#256 0 = 1 by decide]
  evm_tidyK
  ggo []
  rw [Nat.add_comm 1 n, slotMaskRight _ (n := 64) (by decide), w_toNat (by omega),
    Nat.mod_eq_of_lt (by omega : n + 1 < 2 ^ 64), mul, show (1 : U256) = 1#256 by rfl,
    BitVec.one_mul]
  refine Triple.of_imp fun e hk => ⟨g - 74, _, by omega, ?_, hk⟩
  rw [bitwiseOr, BitVec.or_comm, bitwiseAnd, BitVec.and_comm]
  exact merge_storage_field (j := 64) (l := 192) (v := n + 1) rfl _ (by omega)

-- The event and the return each store the new epoch at the free pointer.
set_option maxHeartbeats 1500000 in
private theorem epochEmit {n : Nat} (hs : message.isStatic = false)
    (hg : 2000 ≤ gas) (hn : n < 2 ^ 64) :
    HoareGA fork (Known CODE message 0x2ef
      [w n, w n, 0, w 0xc8, w ADVANCE_EPOCH_SELECTOR]
      96 [(64, wordBytes (128#256))] gas state ss .empty) (fun e =>
      e.running = false ∧ e.error = none ∧ e.output = word n ∧ e.state = state ∧
      e.substate.logs = ss.logs.push
        (epochLog message.currentTarget message.caller.toU256.toNat n)) := by
  ggo []
  refine Triple.seq (log_knownGA (data := wordBytes (w n)) (n := 2) (byte := 0xa2)
    (topics := [w EPOCH_ADVANCED_TOPIC, message.caller.toU256])
    (rest := [w n, w 0xc8, w ADVANCE_EPOCH_SELECTOR]) rfl
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    rfl hs (.inr ⟨List.mem_cons_self, by rw [size_wordBytes]; rfl⟩)
    (by change 1381 ≤ gas - 64; omega)) ?_
  rw [show logCost (2 : Fin 5).val 32#256 = 1381 by decide]
  evm_tidyK
  ggo []
  refine Triple.consequence (return_knownGA (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    List.mem_cons_self (by rw [size_wordBytes]; rfl)) (fun _ a => a) ?_
  rintro e ⟨stop, -, err, out, -, st, sub⟩
  refine ⟨stop, err, ?_, st, ?_⟩
  · rw [out, slotMaskRight _ (n := 64) (by decide), w_toNat (by omega),
      Nat.mod_eq_of_lt hn, wordBytes_w (by omega)]
  · rw [sub]
    simp only [epochLog, slotKey, wordBytes_w (n := n) (by omega), List.map_cons,
      List.map_nil, BitVec.ofNat_toNat, BitVec.setWidth_eq]

-- The overflow path stores the Panic selector and code before REVERT.
set_option maxHeartbeats 1000000 in
/-- An epoch at its maximum reverts with the arithmetic panic. -/
theorem advancePanic (hf : .shapella ≤ fork) (hg : 9500 + storeGas fork ≤ gas)
    (hmax : epochOf state message.currentTarget message.caller.toU256.toNat = 2 ^ 64 - 1) :
    HoareGA fork (Known CODE message 0xe6 [w ADVANCE_EPOCH_SELECTOR]
      96 [(64, wordBytes (w 128))] gas state ss .empty) Failed := by
  refine Triple.seq (epochStart hf hg) ?_
  rintro e ⟨g, bound, hk⟩
  suffices run : HoareGA fork (epochBranch message state ss g) Failed from run e hk
  unfold epochBranch
  rw [hmax]
  ggo []
  intro z hz
  obtain ⟨last, hr, stop, -, err, -⟩ := revertGA (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [hz.2.1]; change 0 ≤ _; omega) z hz.1
  exact ⟨last, hr, stop, by rw [err]; decide⟩

/-- With room to increment, the body either encounters a forbidden SSTORE or
returns the next epoch with a single storage write and log. -/
theorem advanceBody (hf : .shapella ≤ fork) (hg : 9500 + storeGas fork ≤ gas)
    (room : epochOf state message.currentTarget message.caller.toU256.toNat < 2 ^ 64 - 1) :
    HoareG fork (Known CODE message 0xe6 [w ADVANCE_EPOCH_SELECTOR]
      96 [(64, wordBytes (w 128))] gas state ss .empty)
      (fun e => (Stuck e ∧ ¬CanStore message state) ∨
        e.running = false ∧ e.error = none ∧
        e.output = word (epochOf state message.currentTarget message.caller.toU256.toNat + 1) ∧
        Advances state e.state ss.logs e.substate.logs message.currentTarget
          message.caller.toU256.toNat) := by
  let slot := epochSlot message.caller.toU256.toNat
  let tx := state.recordStorageRead message.currentTarget (slotKey slot)
  refine Triple.seq (epochStart hf hg).toG ?_
  rintro e ⟨g, bound, hk⟩
  obtain ⟨z, hr, g', v, hgas, hv, hz⟩ :=
    (epochPack (slot := slot) (state := tx) hf bound room).toG e hk
  suffices run : HoareG fork (Known CODE message 0x2ee
      [w slot, v, w (epochOf state message.currentTarget message.caller.toU256.toNat + 1),
        w (epochOf state message.currentTarget message.caller.toU256.toNat + 1), 0,
        w 0xc8, w ADVANCE_EPOCH_SELECTOR] 96 [(64, wordBytes 128#256)] g'
      (tx.recordStorageRead message.currentTarget (slotKey slot))
      (accessSlot message (accessSlot message ss (w slot)) (w slot)) .empty)
      (fun a => (Stuck a ∧ ¬CanStore message state) ∨
        a.running = false ∧ a.error = none ∧
        a.output = word (epochOf state message.currentTarget message.caller.toU256.toNat + 1) ∧
        Advances state a.state ss.logs a.substate.logs message.currentTarget
          message.caller.toU256.toNat) by
    obtain ⟨last, tail, done⟩ := run z hz
    exact ⟨last, hr.trans tail, done⟩
  refine storeThen (cost := 2000) (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro st sub left hleft static hu hl
  have hw := registryWrite (((ReadsAs.refl state).recordStorageRead _ _).recordStorageRead _ _) hu
  have value : v.toNat = slotWord state message.currentTarget slot + 1 := by
    change v.toNat = slotWord state message.currentTarget slot / 2 ^ 64 * 2 ^ 64 +
      (slotWord state message.currentTarget slot % 2 ^ 64 + 1) at hv
    omega
  rw [value] at hw
  refine Triple.consequence (epochEmit static hleft
    (n := epochOf state message.currentTarget message.caller.toU256.toNat + 1)
    (by omega)).toG (fun _ a => a) ?_
  rintro last ⟨stop, err, out, st', logs⟩
  exact ⟨stop, err, out, room, by rw [st']; exact hw, by rw [logs, hl]; rfl⟩

end AuthorizationRevocationRegistry
