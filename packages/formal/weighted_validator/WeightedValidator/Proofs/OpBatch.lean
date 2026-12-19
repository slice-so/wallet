import WeightedValidator.Proofs.OpMerkleFold

namespace WeightedValidator
open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos off next p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf node root offset ret sibling digest : U256}

variable {threshold final proposal : U256} {sig : ByteArray}

def batchArgs (threshold final proposal : U256) (len off : Nat) (tail : List U256) :=
  threshold :: final :: proposal :: w len :: w off :: w 0x1bf9 :: tail

theorem opBatchStart (hf : .shapella ≤ fork) (ht : tail.length ≤ 15) :
    let args := batchArgs threshold final proposal len off tail
    Hoare fork (KnownAny (codeWith imm) message 0x247f args size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2ccb
        (final :: w 1 :: w len :: w off :: w 0x2490 :: 0 :: 0 :: 0 :: 0 :: args)
        size facts state substate rd e ∨ Failed e) := by
  intro args
  refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold args batchArgs
  validator_until 11467
  exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem opBatchFirst (hf : .shapella ≤ fork) (ht : tail.length ≤ 15) (ok : Bool) :
    let args := batchArgs threshold final proposal len off tail
    Hoare fork (KnownAny (codeWith imm) message 0x2490
      (w next :: root :: w (if ok then 1 else 0) :: 0 :: 0 :: 0 :: 0 :: args)
      size facts state substate rd)
      (fun e => (if ok then KnownAny (codeWith imm) message 0x2ccb
        (proposal :: w next :: w len :: w off :: w 0x24b3 :: 0 :: w next :: root :: 1 :: 0 :: args)
        size facts state substate rd
      else KnownAny (codeWith imm) message 0x1bf9 (0 :: tail) size facts state substate rd) e ∨ Failed e) := by
  intro args
  cases ok <;> simp only [Bool.false_eq_true, ite_false, ite_true] <;>
    refine any_of (cost := 180) (fun _ _ h => KnownAny.of_addGas h) ?_ <;>
    intro gas hg <;> unfold args batchArgs
  · validator_until 7161
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · validator_until 11467
    exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem opBatchSecond {mid : Nat} {pr : U256}
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 15) (ok : Bool) :
    let args := batchArgs threshold final proposal len off tail
    Hoare fork (KnownAny (codeWith imm) message 0x24b3
      (w next :: pr :: w (if ok then 1 else 0) :: 0 :: w mid :: root :: 1 :: 0 :: args)
      size facts state substate rd)
      (fun e => (if ok then KnownAny (codeWith imm) message 0x24cc
        (pr :: w next :: root :: 1 :: 0 :: args) size facts state substate rd
      else KnownAny (codeWith imm) message 0x1bf9 (0 :: tail) size facts state substate rd) e ∨ Failed e) := by
  intro args
  cases ok <;> simp only [Bool.false_eq_true, ite_false, ite_true] <;>
    refine any_of (cost := 180) (fun _ _ h => KnownAny.of_addGas h) ?_ <;>
    intro gas hg <;> unfold args batchArgs
  · validator_until 7161
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · validator_until 9420
    exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The first proof consumes the final leaf, and only its successful return selects
the proposal proof's starting byte. Either refusal returns false to validateUserOp. -/
theorem opBatchRoots (hf : .shapella ≤ fork) (ht : tail.length ≤ 15)
    (loc : SignatureAt message.data sig off) (hl : sig.size < 2 ^ 61)
    (hp : 128 ≤ p) (hb : p ≤ 736) (hi : p ≤ size) (hu : size ≤ 2 ^ 62) :
    let args := batchArgs threshold final proposal sig.size off tail
    Hoare fork (KnownAny (codeWith imm) message 0x247f args size [(64, wordBytes (w p))]
      state substate rd)
      (fun e => (∃ q sz, p ≤ q ∧ q ≤ p + 2 * 255 * 96 ∧ q ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        (KnownAny (codeWith imm) message 0x1bf9 (0 :: tail)
          sz [(64, wordBytes (w q))] state substate rd e ∨
        ∃ root mid pr next, merkleProof sig 1 final.toNat root mid ∧
          merkleProof sig mid proposal.toNat pr next ∧
          KnownAny (codeWith imm) message 0x24cc
            (w pr :: w next :: w root :: 1 :: 0 :: args)
            sz [(64, wordBytes (w q))] state substate rd e)) ∨ Failed e) := by
  intro args
  refine Hoare.any_seq (opBatchStart hf ht)
    (Hoare.any_seq (opMerkleRoot hf (by simp [batchArgs]; omega) loc hl (by decide)
      hp (by omega) hi hu (by validator_dest)) ?_)
  rintro e ⟨ok, root, mid, q, sz, lo, high, inside, upper, proof, frame⟩
  refine Hoare.any_seq (opBatchFirst hf ht ok) ?_ e frame
  cases ok
  · exact fun out h => ⟨out, .refl _, .inl ⟨q, sz, lo, by omega, inside, upper, .inl h⟩⟩
  have first := proof rfl
  have fit : mid ≤ sig.size := first.2.2.1
  refine Hoare.any_seq (opMerkleRoot hf (by simp [batchArgs]; omega) loc hl (by omega)
    (by omega) (by omega) inside upper (by validator_dest)) ?_
  rintro e' ⟨ok', pr, next, r, t, lo', high', inside', upper', proof', frame'⟩
  refine Hoare.any_seq (opBatchSecond hf ht ok') ?_ e' frame'
  intro out h
  refine ⟨out, .refl _, .inl ⟨r, t, by omega, by omega, inside', upper', ?_⟩⟩
  cases ok'
  · exact .inl h
  · exact .inr ⟨root, mid, pr, next, first, proof' rfl, h⟩

end WeightedValidator
