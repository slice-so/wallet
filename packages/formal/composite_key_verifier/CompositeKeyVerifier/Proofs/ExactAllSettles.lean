import CompositeKeyVerifier.Settles
import CompositeKeyVerifier.Proofs.Answers

/-!
# A verifier that settles

`verifierSettles_no_code`: a verifier whose account holds no code in the start state, at an address
that the transaction maps to no precompile, settles on any call data with any gas
(`VerifierSettles`): its message runs no code, ends with no error and all its gas, and returns no
bytes, which is no word of acceptance, and it is not `Accepting` (`not_accepting_of_no_code`). It
shows that the hypothesis `VerifiersSettle` can hold for a key that names a verifier.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-- A verifier whose account holds no code in `start`, at an address that the transaction maps to
no precompile, settles on any call data with any `need`. -/
theorem verifierSettles_no_code {top : Message fork} {start : TransactionState} {verifier : Nat}
    (need : Nat)
    (hcode : (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash =
      EMPTY_CODE_HASH)
    (hpre : top.txEnv.precompiles (toAddressMasked (BitVec.ofNat 256 verifier)) = none)
    (data : ByteArray) : VerifierSettles top start verifier data need := by
  refine ⟨⟨.empty, none, ?_, fun _ => delegatedAddress_empty⟩, ?_⟩
  · rw [hcode]
    simp [TransactionState.getCode]
  intro msg state substate hmsg hreads _
  obtain ⟨code, route, hget, hroute, hm⟩ := id hmsg
  rw [getAccount_of_sameOutside hreads.1, hcode] at hget
  have hempty : code = .empty := by
    simp [TransactionState.getCode] at hget
    exact hget.symm
  subst hempty
  have hroute' : route = none := by
    rcases route with _ | ⟨d, c⟩
    · rfl
    · exact absurd hroute.2.1 (by simp [delegatedAddress_empty])
  subst hroute'
  have hmcode : msg.code = .empty := by rw [hm]; rfl
  have hnoPre : precompileAddress fork msg = none := by
    rw [hm]
    simp [precompileAddress, routeAddr, hpre]
  have hval : ¬(msg.shouldTransferValue = true ∧ msg.value ≠ 0) := by
    rw [hm]
    simp
  have hmap := processMessage_map_val (Meter := Nat) (state := state) (substate := substate)
    (meter := GasMeter.start msg.gas msg.reservoir)
    (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) hval hnoPre
    (runFrame_startFrame_of_code_empty hmcode)
  refine ⟨_, hmap, fun _ => ?_, ⟨fun ⟨_, hsz, _⟩ => ?_, fun h =>
    absurd h (not_accepting_of_no_code hcode hpre)⟩⟩
  · have := LawfulGasMeter.gasHeld_start (Meter := Nat) msg.gas msg.reservoir
    simp [rollbackOnError, advance, startFrame]
    simp only [GasMeter.gasHeld] at this
    omega
  · simp [rollbackOnError, advance, startFrame] at hsz

end CompositeKeyVerifier
