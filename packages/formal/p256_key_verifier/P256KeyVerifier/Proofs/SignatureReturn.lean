import P256KeyVerifier.Proofs.Shapes
import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Assumptions
import BytecodeLogic.CodeSize
import BytecodeLogic.PrecompileCall
import BytecodeLogic.P256Verify

/-!
# The low-s check and the canary

The signature check returns one when the first word is one and s is in the lower half.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {rd : ByteArray} {m size g h r s x y : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}

def signatureStack (m y x s r h : Nat) (rest : List U256) :=
  w m :: 0 :: w y :: w x :: w s :: w r :: w h :: 827#256 :: rest

/-- A code lookup has the same result after the reads of a static call. -/
theorem codeRead {start : TransactionState} (hr : ReadsAs state start) (a : U256) :
    state.getCode (state.getAccount (toAddressMasked a)).codeHash =
      start.getCode (start.getAccount (toAddressMasked a)).codeHash := by
  rw [hr.1.getAccount_eq List.not_mem_nil]
  exact hr.2 _

/- The stack contains six arguments under the comparison and the return address. -/
set_option maxHeartbeats 1500000 in
/-- The comparison at 0x807 and the jump back to 0x33b. -/
theorem signatureReturn (hfork : .fusaka ≤ fork) {v : U256}
    (hs : s < 2 ^ 256) (hstack : rest.length ≤ 1010) (hg : 55 ≤ g) :
    HoareGA fork (Known CODE message 0x807 (signatureStack m y x s r h rest) size
      ((0, wordBytes v) :: facts) g state substate rd)
      (Known CODE message 0x33b
        (w (boolNat (decide (s ≤ HALF_N) && decide (v = 1))) :: rest) size facts
        (g - 55) state substate rd) := by
  unfold signatureStack
  ggo []
  apply Triple.of_imp
  intro e hk
  have he : lessThan (greaterThan (w s) (w HALF_N)) (equal (1#256) v) =
      w (boolNat (decide (s ≤ HALF_N) && decide (v = 1))) := by
    rw [greaterThan_w hs (by decide)]
    have hv : equal (1#256) v = if v = 1 then 1 else 0 := by
      unfold equal
      split <;> split <;> first | rfl | grind
    rw [hv]
    by_cases hle : s ≤ HALF_N <;> by_cases heq : v = 1 <;>
      simp (disch := omega) only [hle, heq, decide_true, decide_false, ite_true, ite_false,
        ite_of_not, ite_of] <;> rfl
  rw [← he]
  exact hk.mono (fun _ hf => List.mem_cons_of_mem _ hf)

/-- A nonempty word skips the canary lookup. -/
theorem signatureNonempty (hfork : .fusaka ≤ fork) {flag : U256}
    (hstack : rest.length ≤ 1010) (hg : 17 ≤ g) :
    HoareGA fork (Known CODE message 0x7d1 (flag :: signatureStack m y x s r h rest)
      size facts g state substate (word 1))
      (Known CODE message 0x807 (signatureStack m y x s r h rest)
        size facts (g - 17) state substate (word 1)) := by
  unfold signatureStack
  gstep
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  ggoto [size_word]

/-- No data leads to the lookup at 0x7e6. -/
theorem signatureEmpty (hfork : .fusaka ≤ fork) {flag : U256}
    (hstack : rest.length ≤ 1010) (hg : 20 ≤ g) :
    HoareGA fork (Known CODE message 0x7d1 (flag :: signatureStack m y x s r h rest)
      size facts g state substate .empty)
      (Known CODE message 0x7e6 (w CANARY :: signatureStack m y x s r h rest)
        size facts (g - 20) state substate .empty) := by
  unfold signatureStack
  gstep
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  ggoto []

end P256KeyVerifier
