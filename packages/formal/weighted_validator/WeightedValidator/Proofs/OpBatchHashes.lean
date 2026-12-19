import WeightedValidator.Proofs.OpBatch
import WeightedValidator.Proofs.OpBatchStruct
import WeightedValidator.Proofs.OpBatchReplay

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

/-- The two calls use the domain without a chain id, first for Proposals and
then for UserOperations, leaving the two hashes in the order expected by _verifyUserOp. -/
theorem opBatchHashes {pr : U256} (hf : .shapella ≤ fork) (ht : tail.length ≤ 28)
    (hp : 128 ≤ p) (hb : p ≤ 50000) (hu : size ≤ 2 ^ 62) :
    let self := message.currentTarget.toU256.toNat
    let a := hashForMode self 0 true (keccak (word PROPOSALS_TYPEHASH ++ word pr.toNat)).toNat
    let b := hashForMode self 0 true (keccak (word USER_OPERATIONS_TYPEHASH ++ word root.toNat)).toNat
    let rest := pr :: w next :: root :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x24cc rest
      size [(64, wordBytes (w p))] state substate rd)
      (fun e => (∃ sz, p + 448 ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        KnownAny (codeWith imm) message 0x254c
          (w b :: w a :: message.caller.toU256 :: 0 :: w 0x255e :: rest)
          sz [(64, wordBytes (w (p + 448)))] state substate rd e) ∨ Failed e) := by
  intro self a b rest
  refine Hoare.any_seq (opBatchEncode hf (tail := tail) (by omega) hp (by omega)
    hu false pr (w next) root 0) ?_
  rintro e ⟨sz, hl, hh, frame⟩
  refine Hoare.any_seq (opBatchStruct (by simp; omega) hp (by omega) hl)
    (Hoare.any_seq (opBatchReplay hf (by simp; omega) (by omega) hl (by omega) hh
      (by validator_dest)) ?_) e frame
  rintro mid ⟨t, low, high, first⟩
  simp only [Bool.false_eq_true, ite_false] at first
  rw [w_toNat (show PROPOSALS_TYPEHASH < 2 ^ 256 by decide)] at first
  refine Hoare.any_seq (opBatchEncode hf (tail := tail) (by omega) (p := p + 96 + 128)
    (by omega) (by omega) high true pr (w next) root (w a)) ?_ mid first
  rintro out ⟨u, lo, up, second⟩
  refine Hoare.any_seq (opBatchStruct (by simp; omega) (by omega) (by omega) lo)
    (Hoare.any_seq (opBatchReplay hf (by simp; omega) (by omega) lo (by omega) up
      (by validator_dest)) ?_) out second
  rintro z ⟨v, lower, upper, done⟩
  simp only [ite_true] at done
  rw [w_toNat (show USER_OPERATIONS_TYPEHASH < 2 ^ 256 by decide),
    show p + 96 + 128 + 96 + 128 = p + 448 by omega] at done
  exact ⟨z, .refl _, .inl ⟨v, by omega, upper, done⟩⟩

end WeightedValidator
