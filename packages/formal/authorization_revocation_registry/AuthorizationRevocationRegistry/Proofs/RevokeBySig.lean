import BytecodeLogic.Top
import BytecodeLogic.PrecompileCall
import AuthorizationRevocationRegistry.Proofs.RevokeBody
import AuthorizationRevocationRegistry.Proofs.ViewShapes

/-! # Revocation after a read-only signature check
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 Address)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState} {ss : Substate}
  {gas size p issuer id : Nat} {rd : ByteArray} {x y z : U256}

/-- Read-only signature verification leaves the revocation's pre-state unchanged. -/
theorem Revokes.afterReads {st after : TransactionState} {sub : Substate}
    {rdLogs : Array Blocks.Log} {registry : Address}
    (hr : ReadsAs st state) (hl : sub.logs = ss.logs)
    (h : Revokes st after sub.logs rdLogs registry issuer id) :
    Revokes state after ss.logs rdLogs registry issuer id := by
  obtain ⟨⟨value, other, accounts, transient, codes⟩, logs⟩ := h
  refine ⟨⟨?_, ?_, ?_, ?_, ?_⟩, by rw [logs, hl]⟩
  · unfold slotWord at value ⊢
    rw [value, (hr.1 registry (by simp)).2.1]
  · intro a k hne
    exact (other a k hne).trans ((hr.1 a (by simp)).2.1 k)
  · intro a
    exact (accounts a).trans (hr.1 a (by simp)).1
  · intro a k
    exact (transient a k).trans ((hr.1 a (by simp)).2.2 k)
  · intro k
    exact (codes k).trans (hr.2 k)

/-- Both decoder failures and checked arithmetic failures preclude a successful return. -/
theorem writeFailure {pc sel cost : Nat} {bound : Nat} {run : MessageRunner fork Nat bound}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (h : ∀ g, cost ≤ g → HoareGA fork (Known CODE message pc [w sel] 96
      [(64, wordBytes (w 128))] g state ss .empty) Failed)
    (hk : Known CODE message pc [w sel] 96 [(64, wordBytes (w 128))] gas state ss .empty e) :
    Safe bound run Q e := by
  exact Safe.of_any (any_of (R := Failed) (fun _ _ a => a) h)
    (fun _ a => Safe.of_failed a) ⟨_, hk⟩

/-- A canonical call of the signed method starts with its selector. -/
theorem signedSelector {signature : ByteArray}
    (hd : message.data = revokeBySigCalldata issuer id signature) (hs : signature.size < 2 ^ 31) :
    4 ≤ (w message.data.size).toNat ∧ selector message.data = REVOKE_BY_SIG_SELECTOR := by
  rw [hd, revokeBySigCalldata]
  constructor
  · simp only [ByteArray.size_append, size_beBytes, size_word, encodeBytes, size_zeros]
    rw [w_toNat (by omega)]
    omega
  · unfold selector
    repeat rw [beAt_append_left (by simp [size_beBytes, size_word])]
    rw [beAt_beBytes, Nat.mod_eq_of_lt (by decide)]

/-- Run the signed call with the interpreter's precompile runner. -/
theorem signedProcess (hf : .shapella ≤ fork) (hc : message.code = CODE)
    (hv : message.value = 0) (hp : precompileAddress fork message = none)
    (spec : SpecOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0 [] 0 [] message.gas state ss .empty)
      (fun e => e.error = none ∧ e.output = .empty ∧
        Revokes state e.state ss.logs e.substate.logs message.currentTarget issuer id)) :
    ∃ e : Evm fork Nat, (processMessage fork message state ss).map Subtype.val = .ok e ∧
      e.error = none ∧ e.output = .empty ∧
      Revokes state e.state ss.logs e.substate.logs message.currentTarget issuer id := by
  have hk : Known CODE message 0 [] 0 [] message.gas state ss .empty
      (startFrame message (startState fork message state) ss
        (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (by rw [startState_of_shapella hf]; exact at_startFrame hc state ss)
  rcases SpecOn.runFrame (bound := message.gas) (runChild := processRunner fork message.gas) spec
      (meets_runsPrecompile message.gas).meetsOk hk
      (Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) with
    ⟨stopped, hrun, hd⟩ |
      ⟨after, caller, msg, resume, lt, e, -, running, sent, hS, ran, -⟩
  · have hmap := processMessage_map_val (Meter := Nat) (state := state) (substate := ss)
      (meter := GasMeter.start message.gas message.reservoir)
      (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) (by rw [hv]; simp) hp hrun
    exact ⟨stopped, by rw [hmap]; simp [Except.map, rollbackOnError_of_error_eq_none hd.1], hd⟩
  · exact absurd ⟨running, caller, msg, resume, sent, hS, lt, e, ran⟩ not_failsOn_processRunner

end AuthorizationRevocationRegistry
