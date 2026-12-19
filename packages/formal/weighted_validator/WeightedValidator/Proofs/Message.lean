import WeightedValidator.Proofs.Zero
import WeightedValidator.Proofs.Calldata

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {sender hash : Nat} {signature : ByteArray}

/-- The caller's configuration and the arguments of _verifySorted after the digest. -/
def VerifyStart (message : Message fork) (state : TransactionState) (len hash sender : Nat)
    (e : Evm fork Nat) : Prop :=
  let cfg := installed state message.currentTarget message.caller
  let b := runtimeDigest message.currentTarget.toU256.toNat hash cfg.installHash
  ∃ s t, ReadsAs s state ∧ KnownAny (codeWith imm) message 0x29ae
    [w cfg.threshold, w len, w 132, b, message.caller.toU256, 0, w 0x223b, b,
      w cfg.threshold, 0, w len, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
    384 [(64, wordBytes (w 384))] s t .empty e

/-- At any gas the decoded message reaches _verifySorted or stops with an error. -/
theorem bodyAny (hf : .shapella ≤ fork) {len : Nat} (hh : hash < 2 ^ 256) :
    Hoare fork (KnownAny (codeWith imm) message 0x21a9
      [w len, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
      96 [(64, wordBytes 128#256)] state substate .empty)
      (fun e => VerifyStart (imm := imm) message state len hash sender e ∨ Failed e) := by
  refine any_of (cost := 7000) ?_ ?_
  · rintro k e ⟨s, t, hs, hk⟩
    exact ⟨s, t, hs, KnownAny.of_addGas hk⟩
  · intro g hg
    refine Triple.consequence (messageBody hf hh hg) (fun _ h => h) ?_
    rintro e ⟨s, t, gas, hs, -, hk⟩
    exact ⟨s, t, hs, gas, hk⟩

/-- Run the decoded call through both storage reads, the digest and the zero threshold exit. -/
theorem zeroRun (hf : .shapella ≤ fork) (hc : message.code = codeWith imm)
    (hd : message.data = messageCalldata sender hash signature) (hv : message.value = 0)
    (hp : precompileAddress fork message = none) (ha : sender < 2 ^ 160)
    (hh : hash < 2 ^ 256) (hs : signature.size < 2 ^ 61)
    (hz : (installed state message.currentTarget message.caller).threshold = 0)
    (hg : 7613 ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = messageWord false ∧ ReadsAs stopped.state state := by
  have words := messageWords sender hash signature ha hh hs
  rw [← hd] at words
  obtain ⟨sel, a, b, c, d, size⟩ := words
  have := padded_lt signature.size
  have run : HoareGA fork (Known (codeWith imm) message 0 [] 0 [] message.gas state substate .empty)
      (fun e => e.running = false ∧ e.error = none ∧ e.output = messageWord false ∧
        ReadsAs e.state state) := by
    refine Triple.seq (decode hf hv sel a b c d size ha (le_padded _) (by omega) (by omega)) ?_
    refine Triple.seq (messageBody hf hh (by omega)) ?_
    rintro e ⟨s, t, g, hr, hgas, hk⟩
    rw [hz] at hk
    obtain ⟨last, steps, stopped, err, out, eq, -⟩ :=
      zeroExit hf hgas _ _ _ _ e hk
    exact ⟨last, steps, stopped, err, out, eq.symm ▸ hr⟩
  obtain ⟨e, hq, hr⟩ := processMessage_of_spec (state := state) (substate := substate)
    (Q := fun e => e.error = none ∧ e.output = messageWord false ∧ ReadsAs e.state state)
    (HoareGA.toG run).toHoare (by simp [hv]) hp
    (by rw [startState_of_shapella hf]; exact known_of_at_empty (at_startFrame hc _ _))
  rw [rollbackOnError_of_error_eq_none hq.1] at hr
  exact ⟨e, hr, hq⟩

end WeightedValidator
