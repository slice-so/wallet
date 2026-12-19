import WeightedValidator.Proofs.Count

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf start ret : U256}

-- Both branches run checked addition, and the short branch also unwinds the return stack.
set_option maxHeartbeats 450000 in
/-- Both calls to _merkleRoot require a full root and one count byte before any load.
A truncated header returns false, a zero root and a zero next offset. -/
theorem opMerkleHeader (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hl : len < 2 ^ 61) (hp : pos < 2 ^ 61)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    let args := leaf :: w pos :: w len :: start :: ret :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x2ccb args size facts state substate rd)
      (fun e => (if pos + 33 ≤ len then
        KnownAny (codeWith imm) message 0x2ced (0 :: 0 :: 0 :: args) size facts state substate rd
      else KnownAny (codeWith imm) message ret.toNat (0 :: 0 :: 0 :: tail)
        size facts state substate rd) e ∨ Failed e) := by
  intro args
  unfold args
  split
  all_goals
    refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
  · parse_until 11501
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · parse_until 11826
    refine Triple.seq (Known.of_atGA fun _ => jumpGA
      (by validator_code) (by validator_code) (by evm_gas) hj) ?_
    exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
