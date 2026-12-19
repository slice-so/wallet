import BytecodeLogic.Call

/-! # Static calls keep the logs of their initial substate

Each nested message starts with empty logs. A static frame cannot append a log, and a
successful child contributes only the logs with which it starts.
-/

namespace BytecodeLogic

open EthLib.Base (Fork Address)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)

variable {fork : Fork}

private def LogFrame (a b : Evm fork Nat) : Prop :=
  b.message = a.message ∧ b.code = a.code ∧ b.substate.logs = a.substate.logs ∧
    b.state.parent = a.state.parent ∧ ∀ x, b.state.getAccount x = a.state.getAccount x

private theorem logStep {a b : Evm fork Nat} (h : StaticStep a b) : LogFrame a b :=
  ⟨h.message, h.code, h.logs, h.parent, getAccount_of_staticStep h⟩

private def LogChild (msg : Message fork) (state : TransactionState) (sub : Substate)
    (_ : Nat) (child : Evm fork Nat) : Prop :=
  StaticMessage state msg → child.substate.logs = sub.logs ∧
    child.state.parent = state.parent ∧ ∀ x, child.state.getAccount x = state.getAccount x

private theorem logFrameRun {bound : Nat} {runner : MessageRunner fork Nat bound}
    (runs : RunnerEnsures (ChildRelByKind LogChild (fun _ _ _ _ _ => True)) runner)
    {evm after : Evm fork Nat} {within : GasMeter.gasHeld evm.gas ≤ bound}
    (h : runFrame (step fork) (step_decreases fork) bound runner evm within = .ok after)
    (hs : StaticFrame evm) : LogFrame evm after := by
  refine rel_runFrame (R := LogFrame) (Inv := StaticFrame)
    (fun _ => ⟨rfl, rfl, rfl, rfl, fun _ => rfl⟩) ?_ ?_
    (fun _ _ _ => logStep (staticStep_exceptionalHalt _ _)) ?_
    (fun caller msg lt ended _ hr => runs caller msg lt ended hr) hs h
  · intro a b c ab bc
    exact ⟨bc.1.trans ab.1, bc.2.1.trans ab.2.1, bc.2.2.1.trans ab.2.2.1,
      bc.2.2.2.1.trans ab.2.2.2.1, fun x => (bc.2.2.2.2 x).trans (ab.2.2.2.2 x)⟩
  · rintro a b ⟨st, code, hold⟩ ⟨hm, hc, -, -, acc⟩
    refine ⟨by rw [hm]; exact st, by rw [hc, hm, code], ?_⟩
    unfold StaticCode
    rw [hm, acc]
    exact hold
  · intro a result static _ hstep
    have facts := staticTouchResult_step static.1 static.2.1 static.2.2 hstep
    cases result with
    | next b => exact logStep facts
    | child caller msg resume =>
      obtain ⟨before, hmsg, -⟩ := facts
      refine ⟨logStep before, ?_⟩
      intro child b hr rel
      obtain ⟨target, ht⟩ := Option.isSome_iff_exists.mp hmsg.2.1
      unfold ChildRelByKind at rel
      rw [ht] at rel
      obtain ⟨logs, par, acc⟩ := rel hmsg
      have ctx := sameContext_of_step_eq_child hstep hr
      refine ⟨ctx.message.trans ((message_incorporateChild _ _).trans before.message),
        ?_, ?_, ?_, ?_⟩
      · rw [ctx.code, incorporateChild]; split <;> exact before.code
      · rw [ctx.substate, incorporateChild]; split <;>
          simp [logs, Substate.child, Substate.empty, before.logs]
      · rw [ctx.state, state_incorporateChild, par, before.parent]
      · intro x
        rw [ctx.state, state_incorporateChild, acc, getAccount_of_staticStep before]

/-- From Paris a static message ends with exactly its initial logs. -/
theorem staticMessageLogs (hf : .paris ≤ fork) {msg : Message fork} {state : TransactionState}
    {sub : Substate} {ended : Evm fork Nat} (hs : StaticMessage state msg)
    (hr : (processMessage fork msg state sub).map Subtype.val = .ok ended) :
    ended.substate.logs = sub.logs := by
  obtain ⟨last, h, rfl⟩ := EthLib.Base.map_ok_iff.mp hr
  have hh := processMessage_frame_byKind (fork := fork) (Meter := Nat)
    (F := fun a b => StaticFrame a → LogFrame a b)
    (Mcall := LogChild) (Mcreate := fun _ _ _ _ _ => True)
    (fun runs _ run => logFrameRun runs run)
    (fun _ _ _ _ => ⟨rfl, rfl, rfl, rfl, fun _ => rfl⟩)
    (fun _ _ hp _ => logStep (staticStep_runPrecompile hp))
    (by
      intro m st entry ss es meter ev entered frame sm
      have start : startState fork m st = st := by
        exact ite_eq_right (show ¬fork < .paris from Nat.not_lt.mpr hf)
      have ent : StaticMessage entry m ∧ es.logs = ss.logs ∧
          entry.parent = st.parent ∧ ∀ x, entry.getAccount x = st.getAccount x := by
        rcases entered with ⟨-, rfl, rfl⟩ | ⟨ht, hm, rfl⟩
        · rw [start]
          exact ⟨sm, rfl, rfl, fun _ => rfl⟩
        · obtain ⟨hc, hn⟩ := sm.2.2.2 ht.1 ht.2
          rw [start, hc] at hm
          have same := TransactionState.sameOutside_moveEther_self hn hm
          exact ⟨StaticMessage.of_sameOutside same sm, by simp [pushTransferLog, hc],
            TransactionState.parent_moveEther hm, fun _ => same.getAccount_eq List.not_mem_nil⟩
      have done := frame (StaticFrame.start ent.1 es meter)
      have par : ev.state.parent = st.parent := done.2.2.2.1.trans ent.2.2.1
      rcases rollbackOnError_cases st ev with ⟨-, he⟩ | ⟨-, he⟩ <;> rw [he]
      · exact ⟨done.2.2.1.trans ent.2.1, par, fun _ => by
          simp [TransactionState.getAccount,
            TransactionState.getAccountOptional_restoreTxState par]⟩
      · exact ⟨done.2.2.1.trans ent.2.1, par, fun x => (done.2.2.2.2 x).trans (ent.2.2.2 x)⟩)
    (fun _ _ _ => trivial) msg.gas
  exact (hh.1 msg state sub _ _ rfl last h hs).1

end BytecodeLogic
