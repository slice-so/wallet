import WeightedValidator.Proofs.ApprovalWeight

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size : Nat} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {tail : List U256}
  {signers prev old value total ends threshold len start final proposal : U256}

def opLastStack (signers prev value total ends threshold len start final proposal account : U256)
    (tail : List U256) :=
  signers :: prev :: value :: total :: ends :: 0 :: threshold :: len :: start :: final ::
    proposal :: account :: 0 :: tail

/-- Only the low 160 bits of the final recovery result must be nonzero. -/
theorem opLastId {dest : U256} (hf : .shapella ≤ fork) (ht : tail.length ≤ 26)
    (jump : isValidJumpDest (validJumpDestinations (codeWith imm)) dest.toNat = true) :
    let locals := opLastStack signers prev old total ends threshold len start final proposal
      message.caller.toU256 (dest :: tail)
    let updated := opLastStack signers prev value total ends threshold len start final proposal
      message.caller.toU256 (dest :: tail)
    Hoare fork (KnownAny (codeWith imm) message 0x273b (value :: locals) size facts state substate rd)
      (fun e => (if value.toNat % 2 ^ 160 = 0 then
        KnownAny (codeWith imm) message dest.toNat (0 :: tail) size facts state substate rd
        else KnownAny (codeWith imm) message 0x2765 updated size facts state substate rd) e ∨ Failed e) := by
  intro locals updated
  refine any_of (cost := 200) ?_ ?_
  · intro k e h
    split at h <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas h
  intro gas hg
  unfold locals updated opLastStack
  validator_until 10069
  rw [slotMaskRight value (n := 160) (by decide)]
  split
  · rename_i hz
    rw [hz]
    validator_until 8849
    refine Triple.seq (Known.of_atGA fun _ => jumpGA
      (by validator_code) (by validator_code) (by evm_gas) jump) ?_
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · rename_i hz
    have hn : w (value.toNat % 2 ^ 160) ≠ 0 := by
      intro eq
      have he := congrArg BitVec.toNat eq
      rw [w_toNat (by omega)] at he
      exact hz he
    validator_until 10085
    exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The final signer selects owners[signer][account] using the calling account. -/
theorem opLastSlot (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 32) :
    let stack := opLastStack signers prev value total ends threshold len start final proposal
      message.caller.toU256 tail
    Hoare fork (KnownAny (codeWith imm) message 0x2765 stack size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x279e (ownerSlot message value ::
        value :: message.caller.toU256 :: 0 :: 0x27aa#256 :: 0 :: stack)
        size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold stack opLastStack
  have k0 : keep 0 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  have k32 : keep 32 32 facts = facts := keep_all_apart fun q h => .inr (hm q h)
  unfold keep at k0 k32
  parse_until 10120
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 10127
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 10137
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 10140
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  evm_tidyK
  rw [k0, k32, k0, k32]
  parse_until 10142
  rw [slotMaskRight value (n := 160) (by decide),
    slotMaskRight message.caller.toU256 (n := 160) (by decide),
    Nat.mod_eq_of_lt (address_lt message.caller),
    wordBytes_w message.caller.toU256.isLt, wordBytes_w (by omega : value.toNat % 2 ^ 160 < 2 ^ 256),
    wordBytes_toNat, wordBytes_toNat]
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq =>
    List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq)⟩

-- The storage read, mask and two stack cleanups share the recorded read.
set_option maxHeartbeats 400000 in
/-- A zero final weight returns false. Otherwise the low 24 bits reach the duplicate scan. -/
theorem opLastWeight {dest : U256} (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 26)
    (jump : isValidJumpDest (validJumpDestinations (codeWith imm)) dest.toNat = true) :
    let stack := opLastStack signers prev value total ends threshold len start final proposal
      message.caller.toU256 (dest :: tail)
    let weight := (installed state message.currentTarget message.caller).weight (value.toNat % 2 ^ 160)
    Hoare fork (KnownAny (codeWith imm) message 0x2765 stack size facts state substate rd)
      (fun e => (∃ st ss, ReadsAs st state ∧
        (if weight = 0 then KnownAny (codeWith imm) message dest.toNat (0 :: tail) size facts st ss rd
        else KnownAny (codeWith imm) message 0x27c1 (w weight :: stack) size facts st ss rd) e)
        ∨ Failed e) := by
  intro stack weight
  refine Hoare.any_seq (opLastSlot hf hs hm (by simp; omega)) ?_
  refine any_of (cost := 2350) ?_ ?_
  · rintro k e ⟨st, ss, reads, result⟩
    refine ⟨st, ss, reads, ?_⟩
    split at result <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas result
  intro g hg
  refine slotReadThen (cost := 250) (Nat.le_trans (by decide) hf)
    (by validator_code) (by validator_code) (by omega) ?_
  intro remaining gas
  simp only [Nat.reduceAdd, stack, opLastStack]
  validator_until 10148
  rw [slotMask _ (n := 24) (by decide)]
  have hw : weight < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
  have he : (state.getStorage message.currentTarget (ownerSlot message value).toBeBytes).toNat %
      2 ^ 24 = weight := rfl
  rw [he]
  generalize weight = n at hw ⊢
  by_cases hz : n = 0
  · simp only [hz, ite_true]
    validator_until 8849
    refine Triple.seq (Known.of_atGA fun _ => jumpGA
      (by validator_code) (by validator_code) (by evm_gas) jump) ?_
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩
  have hn : sub 0 (w n) ≠ 0 := by
    simp [sub]
    intro eq
    have := congrArg BitVec.toNat eq
    rw [w_toNat (by omega : n < 2 ^ 256)] at this
    exact hz this
  simp only [ite_eq_right hz]
  validator_until 10177
  exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩

end WeightedValidator
