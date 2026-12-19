import WeightedValidator.Proofs.OpBatch
import BytecodeLogic.RecoverBytes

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

theorem opBatchSuffix (fit : off + sig.size ≤ message.data.size)
    (eq : slice message.data off (off + sig.size) = sig) (hn : next ≤ sig.size) :
    let suffix := slice sig next sig.size
    off + next + suffix.size ≤ message.data.size ∧
    slice message.data (off + next) (off + next + suffix.size) = suffix := by
  intro suffix
  have sz : suffix.size = sig.size - next := Recovery.size_slice (Nat.le_refl _)
  refine ⟨by omega, ?_⟩
  rw [show off + next + suffix.size = off + sig.size by omega]
  unfold suffix
  conv => rhs; arg 1; rw [← eq]
  simp only [slice, ByteArray.extract_extract, Nat.min_self]

-- The suffix passes through both slice guards and the common operation call site.
set_option maxHeartbeats 600000 in
theorem opBatchSlice {pr : U256} (hf : .shapella ≤ fork) (ht : tail.length ≤ 15)
    (hn : next ≤ len) (hl : len < 2 ^ 61) :
    let rest := pr :: w next :: root :: 1 :: 0 :: batchArgs threshold leaf node len off tail
    Hoare fork (KnownAny (codeWith imm) message 0x254c
      (final :: proposal :: message.caller.toU256 :: 0 :: w 0x255e :: rest)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x256e
        (threshold :: w (len - next) :: w (off + next) :: final :: proposal ::
          message.caller.toU256 :: 0 :: w 0x255e :: rest)
        size facts state substate rd e ∨ Failed e) := by
  intro rest
  refine any_of (cost := 300) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold rest batchArgs
  parse_until 9582
  cnorm [Nat.add_comm next off]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem opBatchReturn {pr answer : U256} :
    Hoare fork (KnownAny (codeWith imm) message 0x255e
      (answer :: pr :: w next :: root :: 1 :: 0 :: batchArgs threshold leaf node len off tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x1bf9 (answer :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold batchArgs
  validator_until 7161
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
