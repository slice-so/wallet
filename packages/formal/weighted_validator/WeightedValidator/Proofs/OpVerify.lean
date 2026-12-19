import WeightedValidator.Proofs.OpReturn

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

/-- A zero threshold makes _verifyUserOp return false without reading the signature. -/
theorem opZeroThreshold (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    Hoare fork (KnownAny (codeWith imm) message 0x256e
      (0 :: len :: start :: final :: proposal :: account :: cfg :: ret :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message ret.toNat
        (0 :: tail) size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 8849
  refine Triple.seq (Known.of_atGA fun _ => jumpGA
    (by validator_code) (by validator_code) (by evm_gas) hj) ?_
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- With a positive threshold _verifyUserOp calls _approvalEnds on the supplied slice. -/
theorem opParseEntry {threshold : U256} (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hn : threshold ≠ 0) :
    Hoare fork (KnownAny (codeWith imm) message 0x256e
      (threshold :: len :: start :: final :: proposal :: account :: cfg :: ret :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2e33
        (len :: start :: w 0x2588 :: 0 :: 0 :: threshold :: len :: start :: final ::
          proposal :: account :: cfg :: ret :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  have hn' : sub 0 threshold ≠ 0 := by simp [sub]; exact hn
  validator_until 11827
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
