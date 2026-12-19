import WeightedValidator.Proofs.OpMerkle
import BytecodeLogic.Layout

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos off next p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf node root offset ret sibling digest : U256}

def merkleStack (pos : Nat) (node : U256) (next : Nat) (root leaf offset : U256)
    (len off : Nat) (ret : U256) (tail : List U256) :=
  w pos :: node :: w next :: root :: 0 :: leaf :: offset :: w len :: w off :: ret :: tail

-- The sibling read traverses checked addition, calldata slicing and the bytes32 conversion.
set_option maxHeartbeats 850000 in
theorem opMerkleRead (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hl : len < 2 ^ 61) (ho : off < 2 ^ 61) (hp : pos + 32 ≤ next) (hn : next ≤ len) :
    let stack := merkleStack pos node next root leaf offset len off ret tail
    Hoare fork (KnownAny (codeWith imm) message 0x2d7d stack size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2dad
        (w (beAt message.data (off + pos) 32) :: stack) size facts state substate rd e ∨ Failed e) := by
  intro stack
  refine any_of (cost := 550) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold stack merkleStack
  parse_until 11681
  cnorm [Nat.add_comm 32 pos, Nat.add_comm pos off, Nat.add_sub_cancel_left]
  parse_until 11693
  cnorm [Nat.add_comm pos off]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem opMerkleAdvance (ht : tail.length ≤ 30) (hp : pos < 2 ^ 61) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e0d
      (digest :: sibling :: merkleStack pos node next root leaf offset len off ret tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2d7d
        (merkleStack (pos + 32) digest next root leaf offset len off ret tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold merkleStack
  parse_until 11645
  cnorm [Nat.add_comm 32 pos]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem opMerkleExit (ht : tail.length ≤ 30) (hn : next < 2 ^ 61)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    Hoare fork (KnownAny (codeWith imm) message 0x2d7d
      (merkleStack next node next root leaf offset len off ret tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message ret.toNat
        (w next :: root :: (if node = root then 1 else 0) :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold merkleStack
  parse_until 11826
  refine Triple.seq (Known.of_atGA fun _ => jumpGA
    (by validator_code) (by validator_code) (by evm_gas) hj) ?_
  rw [show equal root node = (if node = root then 1 else 0) by simp [equal, eq_comm]]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
