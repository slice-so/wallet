import WeightedValidator.Proofs.KeyHash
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
  {rd : ByteArray} {tail : List U256} {digest len off id ret : U256}

def guardStack (id len off digest account : U256) (tail : List U256) :=
  0 :: id :: len :: off :: digest :: account :: 0 :: tail

/-- _recoverSigner computes the owners slot of the low 160 bits of the signer hash
and the caller, preserving memory from the free pointer word onwards. -/
theorem keySlot (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 40) :
    let stack := guardStack id len off digest message.caller.toU256 tail
    let slot := keccak (word message.caller.toU256.toNat ++
      word (keccak (word (id.toNat % 2 ^ 160) ++ word 1)).toNat)
    Hoare fork (KnownAny CODE message 0x2faa (1 :: stack) size facts state substate rd)
      (fun e => KnownAny CODE message 0x2fdc (slot :: stack)
        size facts state substate rd e ∨ Failed e) := by
  intro stack slot
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold stack guardStack
  have k0 : keep 0 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  have k32 : keep 32 32 facts = facts := keep_all_apart fun q h => .inr (hm q h)
  unfold keep at k0 k32
  parse_until 12230
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 12237
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 12247
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 32 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 12250
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 64 ≤ size; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  evm_tidyK
  rw [k0, k32, k0, k32]
  parse_until 12252
  rw [slotMaskRight id (n := 160) (by decide),
    slotMaskRight message.caller.toU256 (n := 160) (by decide),
    Nat.mod_eq_of_lt (address_lt message.caller),
    wordBytes_w message.caller.toU256.isLt, wordBytes_w (by omega : id.toNat % 2 ^ 160 < 2 ^ 256),
    wordBytes_toNat, wordBytes_toNat]
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq =>
    List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq)⟩

/-- _recoverSigner returns zero without entering the verifier for a zero weight.
Only a positive weight reaches _verifiesKey. -/
theorem keyWeight (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (ht : tail.length ≤ 35)
    (hj : isValidJumpDest (validJumpDestinations CODE) ret.toNat = true) :
    let stack := guardStack id len off digest message.caller.toU256 (ret :: tail)
    let weight := (installed state message.currentTarget message.caller).weight (id.toNat % 2 ^ 160)
    Hoare fork (KnownAny CODE message 0x2faa (1 :: stack) size facts state substate rd)
      (fun e => (∃ st ss, ReadsAs st state ∧
        (if weight = 0 then KnownAny CODE message ret.toNat (0 :: tail) size facts st ss rd
         else KnownAny CODE message 0x3256 (len :: off :: digest :: 0x2ff3#256 :: stack)
           size facts st ss rd) e) ∨ Failed e) := by
  intro stack weight
  refine Hoare.any_seq (keySlot hf hs hm (by simp; omega)) ?_
  refine any_of (cost := 2350) ?_ ?_
  · rintro k e ⟨st, ss, reads, result⟩
    refine ⟨st, ss, reads, ?_⟩
    split at result <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas result
  intro g hg
  refine slotReadThen (cost := 250) (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro remaining gas
  simp only [Nat.reduceAdd]
  unfold stack guardStack
  parse_until 12259
  rw [slotMask _ (n := 24) (by decide), isZero_w (by omega)]
  unfold weight installed
  dsimp only
  by_cases zero : weight = 0 <;> unfold weight installed at zero <;> dsimp only at zero
  · simp only [ite_eq_left zero]
    parse_until 9581
    refine Triple.seq (Known.of_atGA fun _ => jumpGA
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_gas) hj) ?_
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩
  · simp only [ite_eq_right zero]
    parse_until 12886
    exact Triple.of_imp fun _ h => ⟨_, _, (ReadsAs.refl state).recordStorageRead _ _, _, h⟩

end WeightedValidator
