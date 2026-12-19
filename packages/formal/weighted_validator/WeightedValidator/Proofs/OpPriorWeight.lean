import WeightedValidator.Proofs.OpLastWeight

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

variable {i : U256}

/-- The proposal weight lookup uses the same mapping as the final signer. -/
theorem opPriorSlot (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 32) :
    let stack := i :: opLastStack signers value value total ends threshold len start final proposal
      message.caller.toU256 tail
    Hoare fork (KnownAny (codeWith imm) message 0x26b1 stack size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x26e9 (ownerSlot message value ::
        value :: message.caller.toU256 :: 0 :: 0x26f5#256 :: 0 :: stack)
        size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold stack opLastStack
  have k0 : keep 0 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  have k32 : keep 32 32 facts = facts := keep_all_apart fun q h => .inr (hm q h)
  unfold keep at k0 k32
  parse_until 9939
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 9946
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 9956
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 9959
  refine Triple.seq (mstore_inGA (by validator_code)
    (by validator_code) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  evm_tidyK
  rw [k0, k32, k0, k32]
  parse_until 9961
  rw [slotMaskRight value (n := 160) (by decide),
    slotMaskRight message.caller.toU256 (n := 160) (by decide),
    Nat.mod_eq_of_lt (address_lt message.caller),
    wordBytes_w message.caller.toU256.isLt, wordBytes_w (by omega : value.toNat % 2 ^ 160 < 2 ^ 256),
    wordBytes_toNat, wordBytes_toNat]
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq =>
    List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq)⟩

-- The storage read and both branches normalize the full proposal stack.
set_option maxHeartbeats 400000 in
/-- The zero-weight branch enters the revert. A positive weight reaches addition. -/
theorem opPriorWeight {dest : U256} (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 26) :
    let stack := i :: opLastStack signers value value total ends threshold len start final proposal
      message.caller.toU256 (dest :: tail)
    let weight := (installed state message.currentTarget message.caller).weight (value.toNat % 2 ^ 160)
    Hoare fork (KnownAny (codeWith imm) message 0x26b1 stack size facts state substate rd)
      (fun e => (∃ st ss, ReadsAs st state ∧
        (if weight = 0 then KnownAny (codeWith imm) message 0x303f (w 0x2706 :: 0 :: stack) size facts st ss rd
        else KnownAny (codeWith imm) message 0x2706 (w weight :: stack) size facts st ss rd) e)
        ∨ Failed e) := by
  intro stack weight
  refine Hoare.any_seq (opPriorSlot hf hs hm (by simp; omega)) ?_
  refine any_of (cost := 2350) ?_ ?_
  · rintro k e ⟨st, ss, reads, result⟩
    refine ⟨st, ss, reads, ?_⟩
    split at result <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas result
  intro g hg
  refine slotReadThen (cost := 250) (Nat.le_trans (by decide) hf)
    (by validator_code) (by validator_code) (by omega) ?_
  intro remaining gas
  simp only [Nat.reduceAdd, stack, opLastStack]
  validator_until 9967
  rw [slotMask _ (n := 24) (by decide)]
  have hw : weight < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
  have he : (state.getStorage message.currentTarget (ownerSlot message value).toBeBytes).toNat %
      2 ^ 24 = weight := rfl
  rw [he]
  generalize weight = n at hw ⊢
  by_cases hz : n = 0
  · simp only [hz, ite_true]
    validator_until 12351
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩
  have hn : sub 0 (w n) ≠ 0 := by
    simp [sub]
    intro eq
    have := congrArg BitVec.toNat eq
    rw [w_toNat (by omega : n < 2 ^ 256)] at this
    exact hz this
  simp only [ite_eq_right hz]
  validator_until 9990
  exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩

end WeightedValidator
