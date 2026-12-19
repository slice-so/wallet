import BytecodeLogic.Copies
import WeightedValidator.Proofs.Count
import BytecodeLogic.SlotWords
import BytecodeLogic.Writes

namespace WeightedValidator

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {base n : Nat}
  {i total weight : Nat} {prev old value : U256}

/-- The proposal signer must strictly exceed the previous signer in its low 160 bits.
The other branch enters the invalid-order revert. -/
theorem opPriorOrder (ht : tail.length ≤ 30) :
    Hoare fork (KnownAny (codeWith imm) message 0x2623
      (value :: w i :: w p :: prev :: old :: tail) size facts state substate rd)
      (fun e => (if prev.toNat % 2 ^ 160 < value.toNat % 2 ^ 160 then
        KnownAny (codeWith imm) message 0x2660 (w i :: w p :: prev :: value :: tail)
          size facts state substate rd
        else KnownAny (codeWith imm) message 0x300d
          (w 0x2660 :: w i :: w p :: prev :: value :: tail) size facts state substate rd) e
        ∨ Failed e) := by
  refine any_of (cost := 110) ?_ ?_
  · intro k e h
    split at h <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas h
  intro gas hg
  validator_until 9812
  rw [slotMask value (n := 160) (by decide), slotMask prev (n := 160) (by decide)]
  validator_until 9813
  rw [greaterThan_w (by omega) (by omega)]
  split
  · validator_until 9824
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · validator_until 12301
    exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- Store the masked identifier in the next unused slot, preserving earlier slots,
the ends array and the free pointer. -/
theorem opPriorStore (ht : tail.length ≤ 30) (hp : p < 2 ^ 64) (hn : n < 2 ^ 61)
    (hi : i < n) (hs : p + 32 + 32 * n ≤ size)
    (hc : (p, wordBytes (w n)) ∈ facts)
    (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ p + 32 + 32 * i ∨ p + 32 + 32 * n ≤ q.1) :
    Hoare fork (KnownAny (codeWith imm) message 0x2660
      (w i :: w p :: prev :: value :: tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x26b1 (w i :: w p :: value :: value :: tail)
        size ((p + 32 + 32 * i, wordBytes (w (value.toNat % 2 ^ 160))) :: facts)
        state substate rd e ∨ Failed e) := by
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 9832
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 9902
  have mul32 : mul 32#256 (w i) = w (32 * i) := (BitVec.ofNat_mul ..).symm
  cnorm [mul32]
  rw [slotMask value (n := 160) (by decide), slotMask _ (n := 160) (by decide),
    w_toNat (by omega : value.toNat % 2 ^ 160 < 2 ^ 256), Nat.mod_mod]
  rw [show 32 + 32 * i + p = p + (32 + 32 * i) by omega]
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega), keep_all_apart (by intro q h; have := hm q h; omega)]
  simp only [Nat.reduceAdd]
  validator_until 9905
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- Add a prior weight and advance the index. -/
theorem opPriorAdvance (ht : tail.length ≤ 30) (hs : total + weight < 2 ^ 256) :
    Hoare fork (KnownAny (codeWith imm) message 0x2706
      (w weight :: w i :: w p :: value :: value :: w total :: tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x25f7
        (w (i + 1) :: w p :: value :: value :: w (total + weight) :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 180) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  parse_until 9719
  cnorm [Nat.add_comm weight total, Nat.add_comm 1 i]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
