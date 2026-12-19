import WeightedValidator.Proofs.SignerEntry
import BytecodeLogic.Layout

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size pos offset len n : Nat} {facts : List (Nat × ByteArray)}
  {rd sig : ByteArray} {tail : List U256} {digest : U256}

-- The two slice checks, bytes2 conversion and checked addition run in one triple.
set_option maxHeartbeats 850000 in
/-- _approvalSigner reads the two-byte signer length and slices the signer after it. -/
theorem keySignerSlice (hf : .shapella ≤ fork)
    (hd : SignatureAt message.data sig offset)
    (hl : sig.size < 2 ^ 61) (hp : pos + len ≤ sig.size)
    (hn : n = beAt sig (pos + 1) 2) (fit : 3 + n ≤ len) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x31fb (signerStack offset pos len digest tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x3230
        (w n :: w (offset + 3 + pos) :: w (3 + n) :: signerStack offset pos len digest tail)
        size facts state substate rd e ∨ Failed e) := by
  have _ho := hd.small
  refine any_of (cost := 700) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hr : beAt message.data (offset + (pos + 1)) 2 = n := by
    rw [hd.read (pos + 1) 2 (by omega), hn]
  have hb := beAt_lt sig (pos + 1) 2
  unfold signerStack
  parse_until 12819
  cnorm [show 1 + (offset + pos) = offset + (pos + 1) by omega, beAt_mask2, hr, mul_pow_div]
  parse_until 12848
  cnorm [show 3 + (offset + pos) = offset + (3 + pos) by omega,
    Nat.add_comm n 3, Nat.add_sub_cancel_left, Nat.add_sub_cancel]
  rw [Nat.mul_div_cancel _ (by decide), Nat.add_comm n 3]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
