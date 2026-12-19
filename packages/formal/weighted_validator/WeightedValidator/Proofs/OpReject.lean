import WeightedValidator.Proofs.Count
import BytecodeLogic.Writes

namespace WeightedValidator

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p : Nat}

variable {len start final proposal account cfg ret : U256} {tail : List U256}
  {facts : List (Nat × ByteArray)} {rd : ByteArray}
  {off pos count length : Nat} {threshold : U256}

/-- A malformed item makes _approvalEnds return a fresh array of length zero. -/
theorem opMalformed (hf : .shapella ≤ fork) (ht : tail.length ≤ 25)
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e4c
      (0 :: 0 :: countStackAt off (w 0x2588) length pos count tail)
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2588 (w p :: tail)
        (memSize size (p + 32)) [(64, wordBytes (w (p + 32))), (p, wordBytes 0)]
        state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 200 + growth size (p + 32)) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  simp only [countStackAt, List.cons_append, List.nil_append]
  validator_until 11867
  refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
    (List.mem_cons_self ..) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 11870
  refine Triple.seq (mstore_wGA (by omega) (by validator_code) (by validator_code) (by omega)) ?_
  ekeep
  validator_until 11877
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by have := le_memSize' size (p + 32); change 64 + 32 ≤ _; omega) (by omega)) ?_
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  ekeep
  validator_until 9608
  cnorm [Nat.add_comm 32 p]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- A zero length at the parse return makes _verifyUserOp return false. -/
theorem opNoApprovals (hf : .shapella ≤ fork) (ht : tail.length ≤ 19)
    (hb : p < 2 ^ 64) (hc : (p, wordBytes 0) ∈ facts)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    Hoare fork (KnownAny (codeWith imm) message 0x2588
      (w p :: 0 :: 0 :: threshold :: len :: start :: final :: proposal :: account :: cfg :: ret :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message ret.toNat
        (0 :: tail) size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 160) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 9612
  refine Triple.seq (mload_wGA (by omega) (by validator_code) (by validator_code) hc (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 8849
  refine Triple.seq (Known.of_atGA fun _ => jumpGA
    (by validator_code) (by validator_code) (by evm_gas) hj) ?_
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
