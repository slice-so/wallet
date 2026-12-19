import WeightedValidator.Proofs.KeyWeight

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- For a parsed key, _recoverSigner tests the installed weight of signerId before
calling _verifiesKey. A zero weight returns zero to _verifySorted. -/
theorem keyGuard {fork : Fork} {message : Message fork} {state : State.TransactionState}
    {substate : Substate} {size pos sender hash next p : Nat} {facts : List (Nat × ByteArray)}
    {rd sig signer signature : ByteArray} {tail : List U256} {digest ret : U256}
    (hf : .shapella ≤ fork) (hd : message.data = messageCalldata sender hash sig)
    (hl : sig.size < 2 ^ 61) (ha : nextApproval sig pos = some (.key signer signature, next))
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) (hi : p ≤ size)
    (hm : ∀ q ∈ facts, 128 ≤ q.1 ∧ q.1 + q.2.size ≤ p)
    (ht : tail.length ≤ 35) (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    let len := w (next - pos)
    let off := w (132 + pos)
    let stack := guardStack (keccak signer) len off digest message.caller.toU256 (ret :: tail)
    let weight := (installed state message.currentTarget message.caller).weight
      (signerId digest.toNat (.key signer signature))
    let mem := (64, wordBytes (w p)) :: facts
    let size' := memSize (memSize size (p + signer.size)) (p + signer.size + 32)
    Hoare fork (KnownAny (codeWith imm) message 0x2f8f
      (len :: off :: digest :: message.caller.toU256 :: 0 :: ret :: tail)
      size mem state substate rd)
      (fun e => (∃ st ss, ReadsAs st state ∧
        (if weight = 0 then KnownAny (codeWith imm) message ret.toNat (0 :: tail) size' mem st ss rd
         else KnownAny (codeWith imm) message 0x3256 (len :: off :: digest :: 0x2ff3#256 :: stack)
           size' mem st ss rd) e) ∨ Failed e) := by
  dsimp only
  refine Hoare.any_seq (signerEntry hf hd hl ha digest (by simp; omega)) ?_
  unfold nextApproval at ha
  split at ha
  · split at ha <;> cases ha
  · dsimp only at ha
    split at ha
    case isFalse => cases ha
    rename_i fit
    cases ha
    let n := beAt sig (pos + 1) 2
    have hn : n < 65536 := beAt_lt sig (pos + 1) 2
    have hs : pos + 3 + n ≤ sig.size := by unfold n; omega
    have bytes : (slice sig (pos + 3) (pos + 3 + n)).size = n := by
      rw [Recovery.size_slice hs]; omega
    rw [bytes]
    refine Hoare.any_seq (keySignerSlice hf hd hl (by omega) rfl (by omega) (by simp; omega)) ?_
    refine Hoare.any_seq (keyCopy hf hd hl hs hp hb (fun q h => (hm q h).2) hi
      (by simp [signerStack]; omega)) ?_
    refine Hoare.any_seq (keyHash hf hb hn (by simp; omega) bytes) ?_
    have hsize := le_memSize size (p + n)
    have hsize' := le_memSize (memSize size (p + n)) (p + n + 32)
    refine keyWeight hf (Nat.le_trans hp (Nat.le_trans hi (Nat.le_trans hsize hsize'))) ?_ ht hj
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact Nat.le_refl _
    · have := (hm q old).1; omega
  · cases ha

/-- After _verifiesKey, _recoverSigner returns the signer hash on success and zero
on refusal. _verifySorted masks this word to an address. -/
theorem keyExit {fork : Fork} {message : Message fork} {state : State.TransactionState}
    {substate : Substate} {size : Nat} {facts : List (Nat × ByteArray)} {rd : ByteArray}
    {tail : List U256} {id len off digest ret : U256} (hf : .shapella ≤ fork)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) (ht : tail.length ≤ 35)
    (accepted : Bool) :
    Hoare fork (KnownAny (codeWith imm) message 0x2ff3
      ((if accepted then 1 else 0) ::
        guardStack id len off digest message.caller.toU256 (ret :: tail))
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message ret.toNat ((if accepted then id else 0) :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold guardStack
  cases accepted
  · simp only [Bool.false_eq_true, ite_false]
    parse_until 9581
    refine Triple.seq (Known.of_atGA fun _ => jumpGA
      (by validator_code) (by validator_code)
      (by evm_gas) hj) ?_
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · simp only [ite_true]
    parse_until 12300
    refine Triple.seq (Known.of_atGA fun _ => jumpGA
      (by validator_code) (by validator_code)
      (by evm_gas) hj) ?_
    exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
