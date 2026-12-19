import EthLib.Execution.Proofs.Evm.Call.CodeRules

/-!
# A static message writes no code

A frame whose message is static cannot run CREATE or CREATE2, and every message that it sends is
a static call. No other step writes code, so the written codes of the state stay as they were.

With the theorems of EthLib on the accounts, the storage and the block, the state at the end of a
static message then reads as the state at its start, from Paris.
-/

namespace BytecodeLogic

open EthLib.Base (Address Fork Hash32 U256)
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.Evm

variable {fork : Fork} {Meter : Type} [GasMeter Meter]

/-- A call sent by a successful call instruction of a static frame is static. -/
theorem callStep_child_isStatic {kind : CallKind} {evm caller : Evm fork Meter}
    {message : Message fork} {resume : Evm fork Meter → Except EvmError (Evm fork Meter)}
    (static : evm.message.isStatic = true)
    (h : callStep kind evm = .ok (.child caller message resume)) : message.isStatic = true := by
  rw [callStep_eq] at h
  obtain ⟨⟨call, e1⟩, h1, h⟩ := EthLib.Base.bind_ok_iff.mp h
  have c1 := (staticStep_popCallOperands h1).1
  dsimp only at h
  split at h
  · simp only [throw, throwThe, MonadExceptOf.throw, bind, Except.bind] at h
    cases h
  have s3 := (c1.trans (staticStep_accessAddress e1 call.address)).trans
    (staticStep_recordAccountRead _ call.address)
  obtain ⟨_, -, h⟩ := EthLib.Base.bind_ok_iff.mp h
  rcases keepReads_eq_ok h with h | ⟨_, hc⟩
  · obtain ⟨⟨callee, e4⟩, h4, h⟩ := EthLib.Base.bind_ok_iff.mp h
    have s4 := s3.trans (staticStep_accessDelegation h4)
    dsimp only at h
    rcases keepReads_eq_ok h with h | ⟨_, hc⟩
    · obtain ⟨⟨subCall, e5⟩, h5, h⟩ := EthLib.Base.bind_ok_iff.mp h
      have s5 := s4.trans (staticStep_payCall h5)
      unfold EthLib.Execution.Evm.finishCall finishCallUsing at h
      split at h
      · cases h
      dsimp only at h
      split at h
      · obtain ⟨_, -, hc⟩ := EthLib.Base.map_ok_iff.mp h; cases hc
      · unfold EthLib.Execution.Evm.genericCall at h
        split at h
        · obtain ⟨_, -, hc⟩ := EthLib.Base.map_ok_iff.mp h; cases hc
        · cases h
          simp only [isStatic_callMessage, Bool.or_eq_true, beq_iff_eq]
          have hm : ∀ x, (callerFrame e5 x).message = e5.message := fun _ => rfl
          exact Or.inr (by rw [hm, s5.message]; exact static)
    · cases hc
  · cases hc

/-- A message sent by a successful step of a static frame is a static call. -/
theorem step_child_static {evm caller : Evm fork Meter} {message : Message fork}
    {resume : Evm fork Meter → Except EvmError (Evm fork Meter)}
    (static : evm.message.isStatic = true)
    (h : step fork evm = .ok (.child caller message resume)) :
    message.isStatic = true ∧ message.target ≠ none := by
  unfold step stepWith at h
  dsimp (config := { zeta := false }) only [id] at h
  split at h
  · dsimp only at h
    split at h
    · cases h
    · split at h
      · cases hr : ‹Evm fork Meter → Except EvmError (Evm fork Meter)› evm with
        | error => simp [hr, Functor.map, Except.map] at h
        | ok after => simp [hr, Functor.map, Except.map] at h
      · split at h
        · rename_i hcall
          rcases messageInstruction_eq_some hcall with ⟨_, rfl⟩ | ⟨_, rfl⟩
          · exact ⟨callStep_child_isStatic static h, callStep_target_ne h⟩
          · exact absurd h (createStep_ne_ok_of_isStatic static)
        · cases h
  · simp [stopStep, Functor.map, Except.map] at h

/-- The relation of two frames behind the theorems below.

From a static frame, the second frame has the message and the written codes of the first. -/
def KeepsWrites (a b : Evm fork Meter) : Prop :=
  a.message.isStatic = true →
    b.state.codeWrites = a.state.codeWrites ∧ b.message = a.message

omit [GasMeter Meter] in
/-- Every write of a step other than the end of a message keeps `KeepsWrites`. -/
theorem frameStepRules_keepsWrites :
    FrameStepRules fork (KeepsWrites (fork := fork) (Meter := Meter)) where
  trans hab hbc hs := by
    obtain ⟨w1, m1⟩ := hab hs
    obtain ⟨w2, m2⟩ := hbc (by rw [m1]; exact hs)
    exact ⟨w2.trans w1, m2.trans m1⟩
  static h _ := ⟨by rw [h.tracker.rest]; rfl, h.message⟩
  sstore _ _ _ _ h _ := ⟨codeWrites_setStorage h, rfl⟩
  tstore _ _ _ _ _ := ⟨rfl, rfl⟩
  log _ hs _ hm _ _ := ⟨by rw [hs], hm⟩
  incrementNonce _ _ _ h _ := ⟨codeWrites_modifyState h, rfl⟩

/-- A call keeps the written codes of its start state, when it is static. -/
def CallKeepsWrites (message : Message fork) (state : TransactionState) (_ : Substate)
    (_ : Meter) (ended : Evm fork Meter) : Prop :=
  message.isStatic = true → ended.state.codeWrites = state.codeWrites

/-- A run of a static frame keeps its written codes.

The runner must end each call by `CallKeepsWrites`; it may end a creation in any way. -/
theorem keepsWrites_runFrame [LawfulGasMeter Meter] {bound : Nat}
    {runChild : MessageRunner fork Meter bound}
    (runs : RunnerEnsures (ChildRelByKind CallKeepsWrites (fun _ _ _ _ _ => True)) runChild)
    {evm after : Evm fork Meter} {within : GasMeter.gasHeld evm.gas ≤ bound}
    (h : runFrame (step fork) (step_decreases fork) bound runChild evm within = .ok after) :
    KeepsWrites evm after := by
  have rules := frameStepRules_keepsWrites (fork := fork) (Meter := Meter)
  intro hs
  refine rel_runFrame (R := KeepsWrites) (Inv := fun e => e.message.isStatic = true)
    rules.refl rules.trans (fun hs r => by rw [(r hs).2]; exact hs)
    (fun _ _ _ => rules.static (staticStep_exceptionalHalt _ _)) ?_
    (fun caller message lt ended _ hrun => runs caller message lt ended hrun) hs h hs
  intro evm' result hs' _ hstep
  -- The generic step lemma asks of each child only that it keeps the written codes.
  rcases rules.step (C := fun caller _ child => child.state.codeWrites = caller.state.codeWrites)
      (fun hc _ => ⟨by rw [state_incorporateChild]; exact hc, message_incorporateChild _ _⟩)
      hstep with ⟨-, after', rfl, hsd⟩ | ⟨-, keeps⟩
  · exact rules.selfdestructStep (fun _ _ hf _ => by
      refine ⟨?_, message_finishSelfdestruct hf⟩
      obtain ⟨run, rfl⟩ := finishSelfdestruct_steps hf
      exact codeWrites_selfdestructTransfer run.stateOk) hsd
  · cases result with
    | next after' => exact keeps
    | child caller message resume =>
      obtain ⟨hstatic, htarget⟩ := step_child_static hs' hstep
      refine ⟨keeps.1, fun child after' hres hc => keeps.2 child after' hres ?_⟩
      unfold ChildRelByKind at hc
      cases ht : message.target with
      | none => exact absurd ht htarget
      | some _ =>
        rw [ht] at hc
        exact hc hstatic

/-- The state that a message enters has the written codes of the state it is sent from. -/
theorem codeWrites_entered {message : Message fork}
    {state entry : TransactionState} {substate entrySubstate : Substate}
    (hentry : Entered fork message state substate entry entrySubstate) :
    entry.codeWrites = state.codeWrites := by
  have hstart : (startState fork message state).codeWrites = state.codeWrites := by
    rcases startState_cases message state with ⟨-, hs⟩ | ⟨-, hs⟩ <;> rw [hs]
    · exact codeWrites_touchAccount state message.currentTarget
  rcases hentry with ⟨-, rfl, -⟩ | ⟨-, hm, -⟩
  · exact hstart
  · exact (codeWrites_moveEther hm).trans hstart

/-- By induction on gas, every static call keeps the written codes of its start state. -/
theorem callKeepsWrites_processMessage [LawfulGasMeter Meter] (n : Nat) :
    ∀ (message : Message fork) (state : TransactionState) (substate : Substate) (meter : Meter)
      (held : GasMeter.gasHeld meter ≤ message.gas), message.gas = n →
      ∀ ended, processMessage fork message state substate meter held = .ok ended →
        CallKeepsWrites message state substate meter ended.val :=
  (processMessage_frame_byKind
    (fork := fork) (Meter := Meter)
    (F := fun a b => a.message.isStatic = true → b.state.codeWrites = a.state.codeWrites)
    (Mcall := CallKeepsWrites) (Mcreate := fun _ _ _ _ _ => True)
    (fun runs _ hrun hs => (keepsWrites_runFrame runs hrun hs).1)
    (fun _ _ _ _ => rfl)
    (fun _ _ hrp _ => by rw [(staticStep_runPrecompile hrp).tracker.rest]; rfl)
    (fun hentry hF hs => by
      have hend := (hF hs).trans (codeWrites_entered hentry)
      rcases rollbackOnError_cases (Meter := Meter) _ _ with ⟨-, hr⟩ | ⟨-, hr⟩ <;> rw [hr]
      · exact (sameWrites_restoreTxState _ _).codeWrites
      · exact hend)
    (fun _ _ _ => trivial) n).1

/-- A static message keeps the written codes of its state.

So it writes no code: CREATE and CREATE2 fail in its frames, and no other step writes code. -/
theorem processMessage_codeWrites_static [LawfulGasMeter Meter]
    {message : Message fork} {state : TransactionState} {substate : Substate} {meter : Meter}
    {held : GasMeter.gasHeld meter ≤ message.gas}
    {ended : { evm : Evm fork Meter // GasMeter.gasHeld evm.gas ≤ message.gas }}
    (hstatic : StaticMessage state message)
    (h : processMessage fork message state substate meter held = .ok ended) :
    ended.val.state.codeWrites = state.codeWrites :=
  callKeepsWrites_processMessage message.gas message state substate meter held rfl ended h
    hstatic.1

/-- Every code read after a static message gives what it gave before. -/
theorem processMessage_getCode_static [LawfulGasMeter Meter]
    {message : Message fork} {state : TransactionState} {substate : Substate} {meter : Meter}
    {held : GasMeter.gasHeld meter ≤ message.gas}
    {ended : { evm : Evm fork Meter // GasMeter.gasHeld evm.gas ≤ message.gas }}
    (hstatic : StaticMessage state message)
    (h : processMessage fork message state substate meter held = .ok ended) :
    ∀ codeHash, ended.val.state.getCode codeHash = state.getCode codeHash := by
  obtain ⟨_, -, hpar, -⟩ := processMessage_touchesOnly_static message.gas message state substate
    meter held rfl hstatic ended h
  intro codeHash
  unfold TransactionState.getCode
  rw [processMessage_codeWrites_static hstatic h, hpar]

/-- From Paris, the state at the end of a static message reads as the state at its start. -/
theorem processMessage_readsAs_static [LawfulGasMeter Meter] (hfork : .paris ≤ fork)
    {message : Message fork} {state : TransactionState} {substate : Substate} {meter : Meter}
    {held : GasMeter.gasHeld meter ≤ message.gas}
    {ended : { evm : Evm fork Meter // GasMeter.gasHeld evm.gas ≤ message.gas }}
    (hstatic : StaticMessage state message)
    (h : processMessage fork message state substate meter held = .ok ended) :
    TransactionState.ReadsAs ended.val.state state :=
  ⟨processMessage_sameOutside_static hfork hstatic h, processMessage_getCode_static hstatic h⟩

end BytecodeLogic
