import BytecodeLogic.PrecompileCall
import BytecodeLogic.Bytes

/-!
# P256VERIFY at address 256

From Fusaka the call costs 6900 gas and returns a word of one or no bytes.
-/

namespace BytecodeLogic

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution.Evm
open Precompiles.P256Verify

variable {fork : Fork}

theorem address256_toNat : (toAddressMasked 256).toU256.toNat = 256 := by decide

theorem isPrecompile_p256 (hf : .fusaka ≤ fork) :
    Precompiles.isPrecompile fork 256 = true := by
  simp [Precompiles.isPrecompile, Precompiles.addedAt, hf]

theorem price_p256 (hf : .fusaka ≤ fork) {data : ByteArray} :
    (Precompiles.price fork 256 data).getD 0 = 6900 := by
  simp [Precompiles.price, isPrecompile_p256 hf, GAS_P256VERIFY]

theorem valid_word : VALID = word 1 := by decide

/-- On five words, P256VERIFY returns the word one exactly on valid signatures. -/
theorem run_p256_ok (hf : .fusaka ≤ fork) {data : ByteArray} {n : Nat}
    (hs : data.size = 160) (h : 6900 ≤ n) :
    Precompiles.run fork 256 data n =
      some (.ok (if isValid data.data.toList then word 1 else .empty)) := by
  simp [Precompiles.run, isPrecompile_p256 hf, p256Verify, GAS_P256VERIFY,
    Nat.not_lt.mpr h, INPUT_BYTES, hs, valid_word, Except.mapError]
  cases isValid data.data.toList <;> rfl

open EthLib.Execution
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)

/-- A run under the transaction runner gives the same output even if the initial substate is
unspecified. The only possible nonempty output is the word one. -/
theorem p256_answer (hf : .fusaka ≤ fork) {top : Message fork} {start : TransactionState}
    {data out : ByteArray} {ok : Bool} (hp : PrecompileReady top start (toAddressMasked 256))
    (hs : data.size = 160) (ans : WordAnswer top start 256 data out ok) :
    out = .empty ∨ (isValid data.data.toList = true ∧ out = word 1) := by
  obtain ⟨msg, st, ss, child, ⟨code, route, hc, hr, hm⟩, reads, ran, -, ho⟩ := ans
  change st.getCode (st.getAccount (toAddressMasked 256)).codeHash = .ok code at hc
  rw [codeHash_of_readsAs reads hp.2] at hc
  have empty : code = .empty := by
    simp [TransactionState.getCode] at hc
    exact hc.symm
  subst code
  rcases route with _ | ⟨d, c⟩
  case some => exact absurd hr.2.1 (by simp [delegatedAddress, isValidDelegation, DELEGATION_SIZE])
  have pre : precompileAddress fork msg = some 256 := by
    refine precompileAddress_of_precompiles (code := toAddressMasked 256)
      (precompile := toAddressMasked 256) ?_ ?_ (isPrecompile_p256 hf)
    · rw [hm]; rfl
    · rw [hm]; exact hp.1
  have ended := processMessage_map_val_precompile (fork := fork) (Meter := Nat)
    (message := msg) (state := st) (substate := ss)
    (meter := GasMeter.start msg.gas msg.reservoir)
    (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start (Meter := Nat) _ _))
    (.inl ⟨by rw [hm]; simp, rfl, rfl⟩) pre
  rw [ran] at ended
  have enabled : msg.disablePrecompiles = false := by rw [hm]; rfl
  have bytes : msg.data = data := by rw [hm]
  rw [← ho, Except.ok.inj ended,
    show GasMeter.start msg.gas msg.reservoir = (msg.gas : Nat) from rfl]
  by_cases enough : 6900 ≤ msg.gas
  · rw [precompileEnd_ok (address := 256) enabled (by rw [bytes]; exact run_p256_ok hf hs enough)]
    simp only [rollbackOnError, startFrame, Option.isSome_none, Bool.false_eq_true, ite_false]
    cases isValid data.data.toList <;> simp
  · have err : Precompiles.run fork 256 msg.data msg.gas =
        some (.error (.p256Verify (.outOfGas 6900 msg.gas))) := by
      simp [Precompiles.run, isPrecompile_p256 hf, p256Verify, GAS_P256VERIFY,
        Nat.lt_of_not_ge enough, Except.mapError]
    left
    simp [runPrecompile, enabled, startFrame, GasMeter.gasLeft, err, rollbackOnError,
      exceptionalHalt]

end BytecodeLogic
