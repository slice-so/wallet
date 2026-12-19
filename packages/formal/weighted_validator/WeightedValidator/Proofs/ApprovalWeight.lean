import WeightedValidator.Proofs.ApprovalOrder
import BytecodeLogic.Addresses

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size : Nat} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {tail : List U256} {prev value digest : U256} {len count total threshold i : Nat}

def ownerSlot (message : Message fork) (value : U256) :=
  keccak (word message.caller.toU256.toNat ++
    word (keccak (word (value.toNat % 2 ^ 160) ++ word 1)).toNat)

/-- The prior approval path in _verifySorted computes owners[signer][account]. -/
theorem priorSlot (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 25) :
    let stack := w i :: verifyLocals len count prev value (w total) (w threshold) digest message.caller.toU256
      (0x223b#256 :: tail)
    Hoare fork (KnownAny CODE message 0x2a4b stack size facts state substate rd)
      (fun e => KnownAny CODE message 0x2a87 (ownerSlot message value ::
          value :: message.caller.toU256 :: 0 :: 0x2a93#256 :: 0 :: w i ::
          verifyLocals len count value value (w total) (w threshold) digest message.caller.toU256
            (0x223b#256 :: tail)) size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold stack verifyLocals
  have k0 : keep 0 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  have k32 : keep 32 32 facts = facts := keep_all_apart fun q h => .inr (hm q h)
  unfold keep at k0 k32
  parse_until 10865
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 10872
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 10882
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 10885
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  evm_tidyK
  rw [k0, k32, k0, k32]
  parse_until 10887
  rw [slotMaskRight value (n := 160) (by decide),
    slotMaskRight message.caller.toU256 (n := 160) (by decide),
    Nat.mod_eq_of_lt (address_lt message.caller),
    wordBytes_w message.caller.toU256.isLt, wordBytes_w (by omega : value.toNat % 2 ^ 160 < 2 ^ 256),
    wordBytes_toNat, wordBytes_toNat]
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq =>
    List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq)⟩

/-- The last approval path in _verifySorted computes owners[signer][account]. -/
theorem lastSlot (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 25) :
    let stack := verifyLocals len count prev value (w total) (w threshold) digest message.caller.toU256
      (0x223b#256 :: tail)
    Hoare fork (KnownAny CODE message 0x2b30 stack size facts state substate rd)
      (fun e => KnownAny CODE message 0x2b64 (ownerSlot message value ::
          0 :: stack) size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold stack verifyLocals
  have k0 : keep 0 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  have k32 : keep 32 32 facts = facts := keep_all_apart fun q h => .inr (hm q h)
  unfold keep at k0 k32
  parse_until 11084
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 11091
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 11101
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 11104
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  evm_tidyK
  rw [k0, k32, k0, k32]
  parse_until 11108
  rw [slotMask value (n := 160) (by decide),
    slotMaskRight message.caller.toU256 (n := 160) (by decide),
    Nat.mod_eq_of_lt (address_lt message.caller),
    wordBytes_w message.caller.toU256.isLt, wordBytes_w (by omega : value.toNat % 2 ^ 160 < 2 ^ 256),
    wordBytes_toNat, wordBytes_toNat]
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq =>
    List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq)⟩

-- The storage read, checked addition and three exits normalize in one triple.
set_option maxHeartbeats 550000 in
/-- The prior approval in _verifySorted must have weight and stay below the threshold. -/
theorem priorWeight (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 25)
    (hlt : total < threshold) (hb : threshold < 2 ^ 24) :
    let weight := (installed state message.currentTarget message.caller).weight (value.toNat % 2 ^ 160)
    Hoare fork (KnownAny CODE message 0x2a4b (w i :: verifyLocals len count prev value (w total)
      (w threshold) digest message.caller.toU256 (0x223b#256 :: tail)) size facts state substate rd)
      (fun e => (∃ st ss, ReadsAs st state ∧
        (if weight = 0 ∨ threshold ≤ total + weight then
          KnownAny CODE message 0x223b (0 :: tail) size facts st ss rd
        else KnownAny CODE message 0x29e4 (w (i + 1) ::
          verifyLocals len count value value (w (total + weight)) (w threshold) digest
            message.caller.toU256 (0x223b#256 :: tail)) size facts st ss rd) e) ∨ Failed e) := by
  intro weight
  refine Hoare.any_seq (priorSlot hf hs hm ht) ?_
  refine any_of (cost := 2500) ?_ ?_
  · rintro k e ⟨st, ss, reads, result⟩
    refine ⟨st, ss, reads, ?_⟩
    split at result <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas result
  intro g hg
  refine slotReadThen (cost := 400) (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro remaining gas
  simp only [Nat.reduceAdd, verifyLocals]
  parse_until 10893
  rw [slotMask _ (n := 24) (by decide)]
  have hw : weight < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
  have he : (state.getStorage message.currentTarget (ownerSlot message value).toBeBytes).toNat %
      2 ^ 24 = weight := rfl
  rw [he]
  generalize weight = n at hw ⊢
  by_cases hz : n = 0
  · simp only [hz, true_or, ite_true]
    parse_until 8763
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩
  have hn : sub 0 (w n) ≠ 0 := by
    simp [sub]
    intro eq
    have := congrArg BitVec.toNat eq
    rw [w_toNat (by omega : n < 2 ^ 256)] at this
    exact hz this
  parse_until 10939
  cnorm [Nat.add_comm n total]
  by_cases below : total + n < threshold
  · simp only [ite_eq_left (show total + n < threshold from below),
      ite_eq_right (show ¬(n = 0 ∨ threshold ≤ total + n) by omega)]
    parse_until 10724
    cnorm [Nat.add_comm 1 i]
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩
  · simp only [ite_eq_right below,
      ite_eq_left (Or.inr (Nat.le_of_not_lt below) : n = 0 ∨ threshold ≤ total + n)]
    parse_until 8763
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩

-- The storage read, checked addition and three exits normalize in one triple.
set_option maxHeartbeats 550000 in
/-- The last approval in _verifySorted must have weight and reach the threshold. -/
theorem lastWeight (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 25)
    (hlt : total < threshold) (hb : threshold < 2 ^ 24) :
    let weight := (installed state message.currentTarget message.caller).weight (value.toNat % 2 ^ 160)
    Hoare fork (KnownAny CODE message 0x2b30 (verifyLocals len count prev value (w total)
      (w threshold) digest message.caller.toU256 (0x223b#256 :: tail)) size facts state substate rd)
      (fun e => (∃ st ss, ReadsAs st state ∧
        (if weight = 0 ∨ total + weight < threshold then
          KnownAny CODE message 0x223b (0 :: tail) size facts st ss rd
        else KnownAny CODE message 0x223b (1 :: tail) size facts st ss rd) e) ∨ Failed e) := by
  intro weight
  refine Hoare.any_seq (lastSlot hf hs hm ht) ?_
  refine any_of (cost := 2500) ?_ ?_
  · rintro k e ⟨st, ss, reads, result⟩
    refine ⟨st, ss, reads, ?_⟩
    split at result <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas result
  intro g hg
  refine slotReadThen (cost := 400) (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro remaining gas
  simp only [Nat.reduceAdd, verifyLocals]
  parse_until 11114
  rw [slotMask _ (n := 24) (by decide)]
  have hw : weight < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
  have he : (state.getStorage message.currentTarget (ownerSlot message value).toBeBytes).toNat %
      2 ^ 24 = weight := rfl
  rw [he]
  generalize weight = n at hw ⊢
  by_cases hz : n = 0
  · simp only [hz, true_or, ite_true]
    parse_until 8763
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩
  have hn : sub 0 (w n) ≠ 0 := by
    simp [sub]
    intro eq
    have := congrArg BitVec.toNat eq
    rw [w_toNat (by omega : n < 2 ^ 256)] at this
    exact hz this
  parse_until 11151
  cnorm [Nat.add_comm n total]
  by_cases below : total + n < threshold
  · simp only [ite_eq_left (show total + n < threshold from below),
      ite_eq_left (Or.inr below : n = 0 ∨ total + n < threshold)]
    parse_until 8763
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩
  · simp only [ite_eq_right below,
      ite_eq_right (show ¬(n = 0 ∨ total + n < threshold) by omega)]
    parse_until 8763
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩

end WeightedValidator
