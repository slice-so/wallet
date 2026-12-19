import WeightedValidator.Proofs.OpMerkleLoop
import BytecodeLogic.ByteStrings
import WeightedValidator.Proofs.SignerEntry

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

-- Both calldata loads use checked offsets and the root also uses a checked slice.
set_option maxHeartbeats 1100000 in
theorem opMerkleFields {sig : ByteArray} (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (loc : SignatureAt message.data sig off) (hl : sig.size < 2 ^ 61)
    (hp : pos + 33 ≤ sig.size) :
    let args := leaf :: w pos :: w sig.size :: w off :: ret :: tail
    let count := (byteAtOrZero sig (pos + 32)).toNat
    Hoare fork (KnownAny (codeWith imm) message 0x2ced (0 :: 0 :: 0 :: args)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x3bb2
        (32#256 :: w count :: w 0x2d41 :: 0 :: w (beAt sig pos 32) :: 0 :: args)
        size facts state substate rd e ∨ Failed e) := by
  intro args count
  have ho := loc.small
  have read : beAt message.data (off + (pos + 32)) 32 / 2 ^ 248 = count := by
    rw [beAt_div248, loc.read _ _ (by omega), beAt_one]
  refine any_of (cost := 700) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold args
  parse_until 11528
  cnorm [Nat.add_comm 32 pos, Nat.add_comm pos off, Nat.add_sub_cancel_left]
  parse_until 11537
  cnorm [Nat.add_comm pos off, loc.read pos 32 (by omega)]
  parse_until 15282
  cnorm [Nat.add_comm 32 pos, Nat.add_comm (pos + 32) off, read]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The multiplication guard divides by 32 and two checked additions form the end offset.
set_option maxHeartbeats 750000 in
theorem opMerkleNext {count : Nat} (ht : tail.length ≤ 30) (hc : count < 256)
    (hl : len < 2 ^ 61) (hp : pos + 33 ≤ len) :
    let args := leaf :: w pos :: w len :: w off :: ret :: tail
    Hoare fork (KnownAny (codeWith imm) message 0x3bb2
      (32#256 :: w count :: w 0x2d41 :: 0 :: root :: 0 :: args) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2d59
        (w (pos + 33 + count * 32) :: root :: 0 :: args) size facts state substate rd e ∨ Failed e) := by
  intro args
  refine any_of (cost := 450) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold args
  have hm : mul (w count) 32#256 = w (count * 32) := (BitVec.ofNat_mul ..).symm
  have hd : div (w (count * 32)) 32#256 = w count := by
    rw [div, ite_eq_right (by decide : (32#256) ≠ 0), w_toNat (by omega)]
    change w (count * 32 / 32) = _
    rw [Nat.mul_div_cancel _ (by decide)]
  validator_until 15294
  rw [hm, hd, show equal (w count) (w count) = 1 by simp [equal]]
  parse_until 11609
  cnorm [Nat.add_comm 33 pos, Nat.add_comm (count * 32) (pos + 33)]
  exact Triple.of_imp fun _ h => ⟨_, by simpa only [Nat.add_assoc] using h⟩


-- The short branch unwinds the tuple and the full branch checks the initial cursor.
set_option maxHeartbeats 450000 in
theorem opMerkleGuard (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (hl : len < 2 ^ 61) (hp : pos + 33 ≤ len) (hn : next < 2 ^ 62)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    Hoare fork (KnownAny (codeWith imm) message 0x2d59
      (w next :: root :: 0 :: leaf :: w pos :: w len :: w off :: ret :: tail)
      size facts state substate rd)
      (fun e => (if next ≤ len then KnownAny (codeWith imm) message 0x2d7d
        (merkleStack (pos + 33) leaf next root leaf (w pos) len off ret tail)
        size facts state substate rd
      else KnownAny (codeWith imm) message ret.toNat (0 :: 0 :: 0 :: tail)
        size facts state substate rd) e ∨ Failed e) := by
  split
  all_goals
    refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
  · unfold merkleStack
    parse_until 11645
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · parse_until 11826
    refine Triple.seq (Known.of_atGA fun _ => jumpGA
      (by validator_code) (by validator_code) (by evm_gas) hj) ?_
    exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
