import CompositeKeyVerifier.Assumptions
import BytecodeLogic.Call

/-!
# What a verifier with no code answers

`Accepting` holds of some verifiers and not of others: a verifier whose account holds no code, at
an address that the transaction maps to no precompile, accepts nothing. Its message runs no code
and returns no bytes, which is no word of acceptance.

`output_accepts_iff`: an output below `2 ^ 256` bytes passes the code's check of 32 bytes of the
word of acceptance exactly when it is that word.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (SameOutside ReadsAs)
open BytecodeLogic

variable {fork : Fork}

theorem delegatedAddress_empty : delegatedAddress .empty = none := by
  simp [delegatedAddress, isValidDelegation, DELEGATION_SIZE]

/-- A message to a verifier whose account holds no code in a state that reads as `start`, at an
address that the transaction maps to no precompile, ends with no error, no output, and the state
it starts from. -/
theorem verifierMessage_no_code {top : Message fork} {start state : TransactionState}
    {verifier : Nat} {data : ByteArray} {msg : Message fork} {substate : Substate}
    (hcode : (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash =
      EMPTY_CODE_HASH)
    (hpre : top.txEnv.precompiles (toAddressMasked (BitVec.ofNat 256 verifier)) = none)
    (hmsg : VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg)
    (hreads : ReadsAs state start) :
    ∃ ended : Evm fork Nat, (processMessage fork msg state substate).map Subtype.val =
      .ok (rollbackOnError state ended) ∧ ended.error = none ∧ ended.output = .empty ∧
      ended.state = startState fork msg state := by
  obtain ⟨code, route, hget, hroute, hm⟩ := hmsg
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
  exact ⟨_, hmap, rfl, rfl, rfl⟩

/-- A verifier whose account holds no code in `start`, at an address that the transaction maps to
no precompile, is not `Accepting`. -/
theorem not_accepting_of_no_code {top : Message fork} {start : TransactionState} {verifier : Nat}
    {data : ByteArray}
    (hcode : (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash =
      EMPTY_CODE_HASH)
    (hpre : top.txEnv.precompiles (toAddressMasked (BitVec.ofNat 256 verifier)) = none) :
    ¬Accepting top start verifier data := by
  rintro ⟨msg, state, substate, child, hmsg, hreads, hrun, -, hsize, -⟩
  obtain ⟨ended, hmap, herr, hempty, -⟩ := verifierMessage_no_code hcode hpre hmsg hreads
  rw [hmap] at hrun
  simp only [Except.ok.injEq] at hrun
  subst hrun
  simp [rollbackOnError, herr, hempty] at hsize

/-! ## The output of acceptance -/

theorem size_resultWord (b : Bool) : (resultWord b).size = 32 := by
  simp [resultWord, word, beBytes]

/-- An output below `2 ^ 256` bytes is 32 bytes of the word of acceptance, as the code counts its
size, exactly when it is the word of acceptance. -/
theorem output_accepts_iff {out : ByteArray} (h : out.size < 2 ^ 256) :
    (out.size % 2 ^ 256 = 32 ∧ out.extract 0 32 = resultWord true) ↔ out = resultWord true := by
  constructor
  · rintro ⟨hs, hx⟩
    rw [Nat.mod_eq_of_lt h] at hs
    rw [← hx, ← hs, ByteArray.extract_zero_size]
  · rintro rfl
    rw [size_resultWord, ← size_resultWord true, ByteArray.extract_zero_size]
    exact ⟨rfl, rfl⟩

/-- A message of the code's STATICCALL that returns exactly the word of acceptance is
`Accepting`. -/
theorem accepting_of_output {top : Message fork} {start state : TransactionState}
    {verifier : Nat} {data : ByteArray} {msg : Message fork} {substate : Substate}
    {child : Evm fork Nat}
    (hmsg : VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg)
    (hreads : ReadsAs state start)
    (hrun : (processMessage fork msg state substate).map Subtype.val = .ok child)
    (herr : child.error = none) (hout : child.output = resultWord true) :
    Accepting top start verifier data :=
  ⟨msg, state, substate, child, hmsg, hreads, hrun, herr,
    ((output_accepts_iff (by rw [hout, size_resultWord]; decide)).mpr hout)⟩

/-- An `Accepting` verifier has a message that ends with no error and whose output, when it is
below `2 ^ 256` bytes, is exactly the word of acceptance. -/
theorem output_of_accepting {top : Message fork} {start : TransactionState} {verifier : Nat}
    {data : ByteArray} (h : Accepting top start verifier data) :
    ∃ (msg : Message fork) (state : TransactionState) (substate : Substate) (child : Evm fork Nat),
      VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg ∧
      ReadsAs state start ∧
      (processMessage fork msg state substate).map Subtype.val = .ok child ∧
      child.error = none ∧ (child.output.size < 2 ^ 256 → child.output = resultWord true) := by
  obtain ⟨msg, state, substate, child, hmsg, hreads, hrun, herr, hacc⟩ := h
  exact ⟨msg, state, substate, child, hmsg, hreads, hrun, herr,
    fun hs => (output_accepts_iff hs).mp hacc⟩

/-- What such a verifier answers is `false`. -/
theorem verifierAnswers_of_no_code {top : Message fork} {start : TransactionState}
    {verifier : Nat} {data : ByteArray}
    (hcode : (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash =
      EMPTY_CODE_HASH)
    (hpre : top.txEnv.precompiles (toAddressMasked (BitVec.ofNat 256 verifier)) = none) :
    verifierAnswers top start verifier data = false := by
  simp [verifierAnswers, not_accepting_of_no_code hcode hpre]

end CompositeKeyVerifier
