import P256KeyVerifier.Proofs.Body
import P256KeyVerifier.Proofs.BodyData
import P256KeyVerifier.Proofs.Entry
import P256KeyVerifier.Proofs.Return
import P256KeyVerifier.Proofs.Key
import BytecodeLogic.Top
import BytecodeLogic.Precompile

/-!
# Entry through the key check and the shared return paths
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState} {substate : Substate}
  {key signature : ByteArray} {hash g : Nat}

/-- The dispatcher, the locals and the key check. -/
theorem body_prefix (hf : .fusaka ≤ fork) (hv : message.value = 0)
    (hd : message.data = verifyCalldata key hash signature)
    (hh : hash < 2 ^ 256) (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61)
    (hg : 689 + KEY_GAS ≤ g) :
    HoareGA fork (Known CODE message 0 [] 0 [] g state substate .empty)
      (fun e => ∃ g', g - (689 + KEY_GAS) ≤ g' ∧
        Known CODE message 0x83
          (w (boolNat (keyOk message.data key.size 132)) :: w (keyY message.data key.size 132) ::
            w (keyX message.data key.size 132) ::
            localsStack 0 0 0 signature.size (sdOf key) hash key.size 132)
          96 [(64, wordBytes (w 128))] g' state substate .empty e) := by
  refine Triple.seq (entry_verify (Nat.le_trans (by decide) hf) hv hd hh hk hs (by omega)) ?_
  refine Triple.seq (body_start (sL := signature.size) (sO := sdOf key) (h := hash)
    (kL := key.size) (kO := 132) hf (by omega)) ?_
  rw [Nat.sub_sub, ← Nat.sub_sub g 689 KEY_GAS]
  exact key_block hf (by omega) (by decide) (by simp [localsStack, argsStack]) (by omega)

/-- The return uses at most the price of the memory bound in addition to its opcodes. -/
theorem body_growth {n size p : Nat} (hs : size ≤ memoryTop n) (hp : p ≤ memoryTop n) :
    growth size p ≤ memoryGasCost (memoryTop n) := by
  have hm : memoryTop n % 32 = 0 := by
    unfold memoryTop
    have := padded_mod n
    omega
  exact Nat.le_trans (Nat.le_add_right _ _) (growth_le (memSize_lt hs hp hm))

variable {sL sO h kL kO y x size : Nat} {b : Bool} {facts : List (Nat × ByteArray)}
  {rd : ByteArray}

/-- The result after both signature branches have joined, or after an invalid key. -/
theorem body_finish (hs : sL < 2 ^ 61) (hm : FreeMemory (memoryTop sL) size facts)
    (hg : 200 + memoryGasCost (memoryTop sL) ≤ g) :
    HoareGA fork (Known CODE message 0x143
        (localsStack (boolNat b) y x sL sO h kL kO) size facts g state substate rd)
      (fun e => e.running = false ∧ e.error = none ∧ e.output = resultWord b ∧
        e.state = state ∧ e.substate = substate) := by
  obtain ⟨p, hp, ht, hsize, rfl⟩ := hm
  have := body_growth hsize ht
  have hpad := padded_lt sL
  unfold memoryTop at ht
  exact returns hp (by omega) (by omega)

/-- The free memory pointer on the path that rejects a key. -/
theorem body_initial_memory (n : Nat) :
    FreeMemory (memoryTop n) 96 [(64, wordBytes (w 128))] :=
  ⟨128, by decide, by unfold memoryTop; omega, by unfold memoryTop; omega, rfl⟩

/-- The prefix spends gas without exceeding the initial gas word. -/
theorem body_prefix_on (hf : .fusaka ≤ fork) (hv : message.value = 0)
    (hd : message.data = verifyCalldata key hash signature)
    (hh : hash < 2 ^ 256) (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61)
    (hg : 689 + KEY_GAS ≤ g) (hw : g < 2 ^ 256) :
    Hoare fork (Known CODE message 0 [] 0 [] g state substate .empty)
      (fun e => ∃ g', g - (689 + KEY_GAS) ≤ g' ∧ g' < 2 ^ 256 ∧
        Known CODE message 0x83
          (w (boolNat (keyOk message.data key.size 132)) :: w (keyY message.data key.size 132) ::
            w (keyX message.data key.size 132) ::
            localsStack 0 0 0 signature.size (sdOf key) hash key.size 132)
          96 [(64, wordBytes (w 128))] g' state substate .empty e) := by
  intro e he
  obtain ⟨e', hr, g', hl, he'⟩ := (body_prefix hf hv hd hh hk hs hg).toG.toHoare e he
  have hle : e'.gas ≤ e.gas := hr.gasHeld_le Step.gasHeld_le
  rw [he.1.2.2.2.2.2.2.1, he'.1.2.2.2.2.2.2.1] at hle
  exact ⟨e', hr, g', hl, by omega, he'⟩

/-- At any gas, a normal return preserves the state and reports the result bit. -/
theorem body_finish_safe {bound : Nat} {runChild : MessageRunner fork Nat bound}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hs : sL < 2 ^ 61) (hm : FreeMemory (memoryTop sL) size facts)
    (post : ∀ last, last.output = resultWord b → last.state = state → Q last)
    (hk : KnownAny CODE message 0x143 (localsStack (boolNat b) y x sL sO h kL kO)
      size facts state substate rd e) : Safe bound runChild Q e := by
  refine Safe.of_any (any_of (cost := 200 + memoryGasCost (memoryTop sL))
    (R := fun last : Evm fork Nat => last.running = false ∧ last.error = none ∧
      last.output = resultWord b ∧ last.state = state ∧ last.substate = substate)
    (fun _ _ h => h) (fun _ hg => body_finish hs hm hg)) ?_ hk
  rintro last ⟨hr, -, ho, hst, -⟩
  exact Safe.of_stopped hr (fun _ => post last ho hst)

/-- Normal completion of the verifier with the decision characterized by `P`. -/
def BodyDone (start : TransactionState) (P : Prop) (e : Evm fork Nat) : Prop :=
  e.error = none ∧ ReadsAs e.state start ∧
    (P → e.output = resultWord true) ∧ (¬P → e.output = resultWord false)

/-- The return after the decision at `0x143`. -/
theorem body_finish_on {start : TransactionState} {P : Prop}
    (hs : sL < 2 ^ 61) (hm : FreeMemory (memoryTop sL) size facts)
    (hg : 200 + memoryGasCost (memoryTop sL) ≤ g)
    (hr : ReadsAs state start) (hb : b = true ↔ P) :
    Hoare fork (Known CODE message 0x143
        (localsStack (boolNat b) y x sL sO h kL kO) size facts g state substate rd)
      (fun e => e.running = false ∧ BodyDone start P e) := by
  refine Triple.consequence (body_finish hs hm hg).toG.toHoare (fun _ h => h) ?_
  rintro e ⟨hrun, herr, hout, hstate, -⟩
  refine ⟨hrun, herr, hstate ▸ hr, fun hp => ?_, fun hp => ?_⟩
  · rw [hout, hb.mpr hp]
  · rw [hout, Bool.eq_false_iff.mpr (mt hb.mp hp)]

/-- Lift the verifier's complete frame to the message that runs it. -/
theorem body_process {P : Prop} (hf : .fusaka ≤ fork) (hc : message.code = CODE)
    (hv : message.value = 0) (hp : precompileAddress fork message = none)
    (spec : SpecOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0 [] 0 [] message.gas state substate .empty) (BodyDone state P)) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      BodyDone state P stopped := by
  have hk : Known CODE message 0 [] 0 [] message.gas state substate .empty
      (startFrame message (startState fork message state) substate
        (GasMeter.start message.gas message.reservoir)) :=
    known_of_at_empty (by
      rw [startState_of_shapella (Nat.le_trans (by decide) hf)]
      exact at_startFrame hc state substate)
  rcases SpecOn.runFrame (bound := message.gas) (runChild := processRunner fork message.gas) spec
      (meets_runsPrecompile message.gas).meetsOk hk
      (Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) with
    ⟨stopped, hrun, hd⟩ |
      ⟨after, caller, msg, resume, lt, e, -, running, sent, hS, ran, -⟩
  · have hmap := processMessage_map_val (Meter := Nat) (state := state) (substate := substate)
      (meter := GasMeter.start message.gas message.reservoir)
      (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) (by rw [hv]; simp) hp hrun
    exact ⟨stopped, by rw [hmap]; simp [Except.map, rollbackOnError_of_error_eq_none hd.1], hd⟩
  · exact absurd ⟨running, caller, msg, resume, sent, hS, lt, e, ran⟩ not_failsOn_processRunner

end P256KeyVerifier
