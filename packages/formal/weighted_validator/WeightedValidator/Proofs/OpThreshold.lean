import WeightedValidator.Proofs.OpScan
import WeightedValidator.Proofs.Count
import WeightedValidator.Proofs.OpVerify

namespace WeightedValidator

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p : Nat}

variable {len start final proposal account cfg ret : U256} {tail : List U256}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {threshold total weight : Nat}
  {i signers prev id ends : U256}

/-- After the duplicate scan _verifyUserOp adds the final weight only for a new signer. -/
theorem opCountLast (ht : tail.length ≤ 37) (hs : total + weight < 2 ^ 256)
    (duplicate : Bool) :
    Hoare fork (KnownAny (codeWith imm) message 0x282a
      (i :: w duplicate.toNat :: w weight :: signers :: prev :: id :: w total :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x283d
        (w duplicate.toNat :: w weight :: signers :: prev :: id ::
          w (total + if duplicate then 0 else weight) :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  cases duplicate
  · parse_until 10301
    cnorm [Nat.add_comm weight total]
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · validator_until 10301
    exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The final comparison in _verifyUserOp accepts equality with the threshold. -/
theorem opThreshold {duplicate : U256}
    (hu : total < 2 ^ 256) (hb : threshold < 2 ^ 256)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    Hoare fork (KnownAny (codeWith imm) message 0x283d
      (duplicate :: w weight :: signers :: prev :: id :: w total :: ends :: 0 :: w threshold ::
        len :: start :: final :: proposal :: account :: cfg :: ret :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message ret.toNat
        (w (if threshold ≤ total then 1 else 0) :: tail) size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 10320
  refine Triple.seq (Known.of_atGA fun _ => jumpGA
    (by validator_code) (by validator_code) (by evm_gas) hj) ?_
  by_cases below : total < threshold
  · cnorm [below, Nat.not_le.mpr below]
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · cnorm [below, Nat.le_of_not_lt below]
    exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- From the last positive weight, _verifyUserOp scans proposalSigners and returns
the threshold decision with the final signer counted once. -/
theorem opFinish (hf : .shapella ≤ fork) (ht : tail.length ≤ 26) (hp : p < 2 ^ 64)
    (ids : List Nat) (hb : ids.length < 2 ^ 61) (hc : (p, wordBytes (w ids.length)) ∈ facts)
    (entries : ∀ j (hj : j < ids.length), ids[j] < 2 ^ 160 ∧
      (p + 32 + 32 * j, wordBytes (w ids[j])) ∈ facts)
    (hs : total + weight < 2 ^ 256) (hu : threshold < 2 ^ 256)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    let extra := if id.toNat % 2 ^ 160 ∈ ids then 0 else weight
    Hoare fork (KnownAny (codeWith imm) message 0x27c1
      (w weight :: w p :: prev :: id :: w total :: ends :: 0 :: w threshold :: len ::
        start :: final :: proposal :: account :: cfg :: ret :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message ret.toNat
        (w (if threshold ≤ total + extra then 1 else 0) :: tail)
        size facts state substate rd e ∨ Failed e) := by
  intro extra
  let rest := ends :: 0 :: w threshold :: len :: start :: final :: proposal :: account :: cfg :: ret :: tail
  have room : rest.length ≤ 36 := by simp [rest]; omega
  refine Hoare.any_seq (Q := KnownAny (codeWith imm) message 0x27c4
    (w 0 :: 0 :: w weight :: w p :: prev :: id :: w total :: rest) size facts state substate rd) ?_ ?_
  · refine any_of (cost := 20) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
    unfold rest
    validator_until 10180
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  intro e h
  obtain ⟨a, ha, ⟨j, ka⟩ | fail⟩ := opDuplicateScan (by simp; omega) hp hb hc ids
    (by simp) (by simpa only [Nat.zero_add] using entries) e h
  case inr => exact ⟨a, ha, .inr fail⟩
  let dup := decide (id.toNat % 2 ^ 160 ∈ ids)
  have he : (if dup then 0 else weight) = extra := by simp [dup, extra]
  have hw : w (if id.toNat % 2 ^ 160 ∈ ids then 1 else 0) = w dup.toNat := by
    unfold dup
    by_cases mem : id.toNat % 2 ^ 160 ∈ ids <;> simp [mem]
  rw [hw] at ka
  obtain ⟨b, hb', kb | fail⟩ := opCountLast (by omega) hs dup a ka
  case inr => exact ⟨b, ha.trans hb', .inr fail⟩
  rw [he] at kb
  have limit : total + extra < 2 ^ 256 := by unfold extra; split <;> omega
  obtain ⟨z, hz, result⟩ := opThreshold limit hu hj b kb
  exact ⟨z, ha.trans (hb'.trans hz), result⟩

end WeightedValidator
