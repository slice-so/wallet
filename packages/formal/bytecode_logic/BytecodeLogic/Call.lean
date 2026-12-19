import BytecodeLogic.Safe
import BytecodeLogic.StaticCodes

/-!
# Calls

The runner of messages that runs each call by `processMessage` (`Runs`, `meets_runs`); the step of
a call that finds no code for its address, or that is too deep; the gas of the access to an
account and to the delegate of its route, and the gas that a call passes on; `Safe` back along a
step that fails and along a step that sends a message (`Safe.of_call`); and the states that a call
leaves, which read as the caller's.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (SameOutside ReadsAs)
open GasCosts

variable {fork : Fork}

/-! ## The runner -/

/-- The frame that ends a call is the frame of `processMessage` from the caller's state and the
substate that the interpreter gives a nested message. -/
def Runs (caller : Evm fork Nat) (msg : Message fork) (child : Evm fork Nat) : Prop :=
  msg.target = none ∨
    (processMessage fork msg caller.state caller.substate.child).map Subtype.val = .ok child

/-- The runner of the messages of a message runs each call by `processMessage`. -/
theorem meets_runs (fork : Fork) (bound : Nat) :
    Meets (bound := bound) (Runs (fork := fork)) (processRunner fork (Meter := Nat) bound) := by
  refine ⟨fun caller message _ ended h => ?_, (meets_process fork bound).aborts⟩
  unfold processRunner at h
  split at h
  · exact .inr (by rw [h]; rfl)
  · rename_i ht
    exact .inl ht

/-- A runner that runs each call by `processMessage` runs its precompiles exactly. -/
theorem meets_precompile_of_runs {bound : Nat} {runChild : MessageRunner fork Nat bound}
    (meets : Meets Runs runChild) : Meets RunsPrecompile runChild := by
  refine ⟨fun caller msg lt child ran addr target pre entry sub entered => ?_, meets.aborts⟩
  rcases meets.ok caller msg lt child ran with h | h
  · rw [h] at target
    contradiction
  have hp := processMessage_map_val_precompile
    (meter := GasMeter.start msg.gas msg.reservoir)
    (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start (Meter := Nat) _ _)) entered pre
  rw [h] at hp
  exact Except.ok.inj hp

/-! ## Memory -/

/-- A write of at most 32 bytes at 0 keeps every fact from 32 on. -/
theorem holdsAll_write_low {memory W : ByteArray} {facts : List (Nat × ByteArray)}
    (hW : W.size ≤ 32) (h32 : 32 ≤ memory.size) (h : HoldsAll memory facts)
    (hfar : ∀ f ∈ facts, 32 ≤ f.1) :
    HoldsAll (memoryWrite memory 0 W) ((0, W) :: facts) := by
  have hall := holdsAll_memoryWrite (facts := facts) (start := 0) (value := W) (by omega) h
  intro f hf
  rcases List.mem_cons.mp hf with rfl | hf
  · exact hall _ List.mem_cons_self
  · exact hall f (List.mem_cons_of_mem _ (List.mem_filter.mpr ⟨hf, by
      simp [Apart]; have := hfar f hf; omega⟩))

/-- A memory of at least 32 bytes holds its first 32 bytes at 0. -/
theorem holds_low {memory : ByteArray} (h32 : 32 ≤ memory.size) :
    Holds memory 0 (memoryReadBytes memory 0 32) := by
  have hs : (memoryReadBytes memory 0 32).size = 32 := size_memoryReadBytes (by omega)
  exact ⟨by rw [hs]; omega, by rw [hs]⟩

/-! ## The step of a call -/

/-- The step of a call fails when the state gives no code for the address. -/
theorem callStep_fails_of_missing_account {kind : CallKind}
    {evm : Evm fork Nat} {g a i isz o osz : U256} {rest : List U256}
    {e : State.StateError}
    (hst : evm.stack.val =
      g :: a :: ((if kind.sendsValue then [0] else []) ++ i :: isz :: o :: osz :: rest))
    (hfork : .berlin ≤ fork)
    (hmissing : evm.state.getCode (evm.state.getAccount (toAddressMasked a)).codeHash =
      .error e) :
    StepFails (callStep kind evm) := by
  rcases evm with ⟨pc, ⟨l, hl⟩, memory, code, valid, gas, running, message, output, returnData,
    state, substate, error⟩
  simp only at hst
  subst hst
  simp only at hmissing ⊢
  have hab : (EvmError.state e).aborts = true := rfl
  by_cases hG : fork ≥ .glamsterdam
  · by_cases hk1 : gas <
        callBaseCost fork (!decide (toAddressMasked a ∈ substate.accessedAddresses)) +
        (extendMemory memory.size [(i, isz), (o, osz)]).cost
    · refine .inl ⟨.outOfGas, ?_⟩
      cases kind <;>
      simp [callStep_eq, popCallOperands, popCallValue, CallKind.sendsValue, popWord, Stack.pop,
        bind, Except.bind, pure, Except.pure, accessAddress, hfork, checkGas, hG, callValueCost,
        hk1, GasMeter.gasLeft, throw, throwThe, MonadExceptOf.throw]
    · refine .inl ⟨.state e, ?_⟩
      cases kind <;>
      simp [hab, callStep_eq, popCallOperands, popCallValue, CallKind.sendsValue, popWord,
        Stack.pop, bind, Except.bind, pure, Except.pure, accessAddress, hfork, checkGas, hG,
        accessDelegation, bindDelegation, accountCode, recordAccountRead, hmissing,
        Except.mapError, keepReads, callValueCost, hk1, GasMeter.gasLeft]
  · refine .inl ⟨.state e, ?_⟩
    cases kind <;>
    simp [hab, callStep_eq, popCallOperands, popCallValue, CallKind.sendsValue, popWord, Stack.pop,
      bind, Except.bind, pure, Except.pure, accessAddress, hfork, checkGas, hG, accessDelegation,
      bindDelegation, accountCode, recordAccountRead, hmissing,
      Except.mapError, keepReads]

/-- The step of a call past the depth limit goes on with the reads of the address, the route and
the current account recorded. -/
theorem callStep_deep_state (hfork : .berlin ≤ fork) {kind : CallKind}
    {evm : Evm fork Nat} {g a i isz o osz : U256} {rest : List U256} {calleeCode : ByteArray}
    {route : Route}
    (hst : evm.stack.val =
      g :: a :: ((if kind.sendsValue then [0] else []) ++ i :: isz :: o :: osz :: rest))
    (hcode : evm.state.getCode (evm.state.getAccount (toAddressMasked a)).codeHash = .ok calleeCode)
    (hroute : Routes fork evm.state calleeCode route)
    (hdeep : STACK_DEPTH_LIMIT < evm.message.depth + 1)
    (hgas : callBaseCost fork (decide (toAddressMasked a ∉ evm.substate.accessedAddresses)) +
      routeCost fork (evm.substate.accessedAddresses.insert (toAddressMasked a)) route +
      (extendMemory evm.memory.size [(i, isz), (o, osz)]).cost ≤ evm.gas) :
    ∃ after, callStep kind evm = .ok (.next after) ∧
      after.state = (routeState (evm.state.recordAccountRead (toAddressMasked a)) route).recordAccountRead
        evm.message.currentTarget := by
  obtain ⟨stack, hstack, h⟩ := callStep_of_routes hfork hst hcode hroute rfl rfl rfl
  simp only at h
  generalize callBaseCost fork (decide (toAddressMasked a ∉ evm.substate.accessedAddresses)) =
    cb at h hgas ⊢
  generalize routeCost fork (evm.substate.accessedAddresses.insert (toAddressMasked a)) route =
    dc at h hgas ⊢
  generalize extendMemory evm.memory.size [(i, isz), (o, osz)] = growth at h hgas ⊢
  have htw : Fork.tangerineWhistle ≤ fork := Nat.le_trans (by decide) hfork
  have hmx : maxMessageCallGas (evm.gas - growth.cost - (cb + dc)) ≤
      evm.gas - growth.cost - (cb + dc) := Nat.sub_le _ _
  have hcost : (messageCallGas fork 0 g.toNat evm.gas growth.cost (cb + dc)).cost =
      (messageCallGas fork 0 g.toNat evm.gas growth.cost (cb + dc)).subCall + (cb + dc) := by
    simp [messageCallGas, messageCallGasUsing]
  have hsub : (messageCallGas fork 0 g.toNat evm.gas growth.cost (cb + dc)).subCall ≤
      evm.gas - growth.cost - (cb + dc) := by
    simp only [messageCallGas, messageCallGasUsing, htw,
      show cb + dc + growth.cost ≤ evm.gas by omega]
    simp only [and_self, ↓reduceIte, Nat.add_zero]
    omega
  have c1 : ¬ evm.gas < cb + growth.cost := by omega
  have c2 : ¬ evm.gas < cb + growth.cost + dc := by omega
  have c3 : ¬ evm.gas <
      (messageCallGas fork 0 g.toNat evm.gas growth.cost (cb + dc)).cost + growth.cost := by omega
  simp only [c1, c2, c3, and_false, ↓reduceIte] at h
  generalize hf : finishCall (fork := fork) (Meter := Nat) kind _ _ _ _ _ _ = x at h
  cases x with
  | error e =>
    have hlen : stack.val.length ≠ STACK_LIMIT := by
      rw [hstack]
      have := evm.stack.property
      rw [hst] at this
      cases kind <;> simp [CallKind.sendsValue] at this <;> omega
    simp [finishCall, finishCallUsing, genericCall, skipCall, refillStateGas, GasMeter.refill,
      hdeep, pushWord, Stack.push, hlen, bind, Except.bind, pure, Except.pure, Functor.map,
      Except.map] at hf
  | ok r =>
    obtain ⟨after, stack', rfl, hst', rfl⟩ := finishCall_of_skip (.inr (by exact hdeep)) hf
    refine ⟨_, h, ?_⟩
    simp [advance]

/-- A call too deep, to an account whose code routes nowhere, pushes 0 and leaves no return data. -/
theorem callStep_deep_none (hfork : .berlin ≤ fork) {kind : CallKind}
    {evm : Evm fork Nat} {g a i isz o osz : U256} {rest : List U256} {calleeCode : ByteArray}
    (hst : evm.stack.val =
      g :: a :: ((if kind.sendsValue then [0] else []) ++ i :: isz :: o :: osz :: rest))
    (hcode : evm.state.getCode (evm.state.getAccount (toAddressMasked a)).codeHash = .ok calleeCode)
    (hroute : Routes fork evm.state calleeCode none)
    (hdeep : STACK_DEPTH_LIMIT < evm.message.depth + 1)
    (hgas : callBaseCost fork (decide (toAddressMasked a ∉ evm.substate.accessedAddresses)) +
      (extendMemory evm.memory.size [(i, isz), (o, osz)]).cost ≤ evm.gas) :
    ∃ after, callStep kind evm = .ok (.next after) ∧
      after.code = evm.code ∧ after.validJumpDestinations = evm.validJumpDestinations ∧
      after.message = evm.message ∧ after.pc = evm.pc + 1 ∧ after.stack.val = 0 :: rest ∧
      after.running = evm.running ∧ after.error = evm.error ∧ after.output = evm.output ∧
      after.returnData = .empty ∧
      after.memory = memoryExtend evm.memory
        (extendMemory evm.memory.size [(i, isz), (o, osz)]).expandBy ∧
      after.gas = evm.gas -
        (callBaseCost fork (decide (toAddressMasked a ∉ evm.substate.accessedAddresses)) +
        (extendMemory evm.memory.size [(i, isz), (o, osz)]).cost) ∧
      after.state = (evm.state.recordAccountRead (toAddressMasked a)).recordAccountRead
        evm.message.currentTarget ∧
      after.substate = { evm.substate with
        accessedAddresses := evm.substate.accessedAddresses.insert (toAddressMasked a) } := by
  obtain ⟨stack, hstack, h⟩ := callStep_of_routes hfork hst hcode hroute rfl rfl rfl
  simp only [routeCost, Nat.add_zero, routeState, routeSub] at h
  generalize callBaseCost fork (decide (toAddressMasked a ∉ evm.substate.accessedAddresses)) =
    cb at h hgas ⊢
  generalize extendMemory evm.memory.size [(i, isz), (o, osz)] = growth at h hgas ⊢
  have htw : Fork.tangerineWhistle ≤ fork := Nat.le_trans (by decide) hfork
  have hmx : maxMessageCallGas (evm.gas - growth.cost - cb) ≤
      evm.gas - growth.cost - cb := Nat.sub_le _ _
  have hcost : (messageCallGas fork 0 g.toNat evm.gas growth.cost cb).cost =
      (messageCallGas fork 0 g.toNat evm.gas growth.cost cb).subCall + cb := by
    simp [messageCallGas, messageCallGasUsing]
  have hsub : (messageCallGas fork 0 g.toNat evm.gas growth.cost cb).subCall ≤
      evm.gas - growth.cost - cb := by
    simp only [messageCallGas, messageCallGasUsing, htw,
      show cb + growth.cost ≤ evm.gas by omega]
    simp only [and_self, ↓reduceIte, Nat.add_zero]
    have := Nat.min_le_right g.toNat (maxMessageCallGas (evm.gas - growth.cost - cb))
    omega
  have c1 : ¬ evm.gas < cb + growth.cost := by omega
  have c3 : ¬ evm.gas <
      (messageCallGas fork 0 g.toNat evm.gas growth.cost cb).cost + growth.cost := by omega
  simp only [c1, c3, and_false, ↓reduceIte] at h
  generalize hf : finishCall (fork := fork) (Meter := Nat) kind _ _ _ _ _ _ = x at h
  cases x with
  | error e =>
    have hlen : stack.val.length ≠ STACK_LIMIT := by
      rw [hstack]
      have := evm.stack.property
      rw [hst] at this
      cases kind <;> simp [CallKind.sendsValue] at this <;> omega
    simp [finishCall, finishCallUsing, genericCall, skipCall, refillStateGas, GasMeter.refill,
      hdeep, pushWord, Stack.push, hlen, bind, Except.bind, pure, Except.pure, Functor.map,
      Except.map] at hf
  | ok r =>
    obtain ⟨after, stack', rfl, hst', rfl⟩ := finishCall_of_skip (.inr (by exact hdeep)) hf
    refine ⟨_, h, ?_⟩
    simp only [advance, hst', hstack, GasMeter.credit, GasMeter.refill, GasMeter.drain, true_and]
    have := Nat.min_le_right g.toNat (maxMessageCallGas (evm.gas - growth.cost - cb))
    exact ⟨by omega, trivial⟩

/-! ## Gas -/

/-- From Berlin, the access to an account by a call costs at most 3000, cold or warm. -/
theorem callBaseCost_le (hfork : .berlin ≤ fork) (cold : Bool) : callBaseCost fork cold ≤ 3000 := by
  have hb : fork ≥ .berlin := hfork
  simp only [callBaseCost, hb, ite_true, accountAccessCost, gasSchedule, WARM_ACCESS]
  split <;> (try split) <;> decide

/-- From Berlin, the access to the delegate of a route costs at most 3000, cold or warm. -/
theorem routeCost_le (hfork : .berlin ≤ fork) (accessed : Std.ExtTreeSet Address)
    (route : Route) : routeCost fork accessed route ≤ 3000 := by
  rcases route with _ | ⟨d, c⟩
  · simp [routeCost]
  · have := callBaseCost_le hfork (decide (d ∉ accessed))
    have hb : fork ≥ .berlin := hfork
    simp only [callBaseCost, hb, ite_true] at this
    exact this

/-- The gas that a STATICCALL that asks for all the frame's gas passes on. -/
theorem subCall_all (hfork : .berlin ≤ fork) {g cb : Nat} (h : cb ≤ g) :
    (messageCallGas fork 0 g g 0 cb).subCall = maxMessageCallGas (g - cb) := by
  have htw : fork ≥ Fork.tangerineWhistle := Nat.le_trans (by decide) hfork
  simp only [messageCallGas, messageCallGasUsing, htw, Nat.add_zero, Nat.sub_zero, h, and_self,
    ↓reduceIte, maxMessageCallGas]
  omega

theorem cost_call {g G cb : Nat} :
    (messageCallGas fork 0 G g 0 cb).cost = (messageCallGas fork 0 G g 0 cb).subCall + cb := by
  simp [messageCallGas, messageCallGasUsing]

/-! ## States -/

/-- A state with reads recorded along a route reads as the state before them. -/
theorem readsAs_routeState {state start : TransactionState} (h : ReadsAs state start)
    (a b : Address) (route : Route) :
    ReadsAs ((routeState (state.recordAccountRead a) route).recordAccountRead b) start := by
  rcases route with _ | ⟨d, c⟩
  · exact (h.recordAccountRead a).recordAccountRead b
  · exact ((h.recordAccountRead a).recordAccountRead d).recordAccountRead b

theorem getCode_routeState (state : TransactionState) (a b : Address) (route : Route)
    (x : Address) :
    ((routeState (state.recordAccountRead a) route).recordAccountRead b).getCode
        (((routeState (state.recordAccountRead a) route).recordAccountRead b).getAccount
          x).codeHash =
      state.getCode (state.getAccount x).codeHash := by
  rcases route with _ | ⟨d, c⟩ <;> rfl

theorem getAccount_routeState (state : TransactionState) (a b : Address) (route : Route)
    (x : Address) :
    ((routeState (state.recordAccountRead a) route).recordAccountRead b).getAccount x =
      state.getAccount x := by
  rcases route with _ | ⟨d, c⟩ <;> rfl

theorem getAccount_of_sameOutside {start state : TransactionState} (h : SameOutside [] start state)
    (address : Address) : state.getAccount address = start.getAccount address := by
  have := (h address (by simp)).1
  simp [TransactionState.getAccount, this]

/-- A state that reads as another holds the same code at each account. -/
theorem codeHash_of_readsAs {st state : TransactionState} {address : EthLib.Base.Address}
    {h : EthLib.Base.Hash32} (hr : ReadsAs st state) (hc : (state.getAccount address).codeHash = h) :
    (st.getAccount address).codeHash = h := by
  rw [hr.1.getAccount_eq List.not_mem_nil]
  exact hc

theorem restoreTxState_self (s : TransactionState) : s.restoreTxState s = s := by
  cases s; rfl

/-! ## Runs that end with no error -/

variable {bound : Nat} {runChild : MessageRunner fork Nat bound}

/-- A step that fails gives no run that ends with no error. -/
theorem Safe.of_stepFails {Q : Evm fork Nat → Prop} {evm : Evm fork Nat}
    (running : evm.running = true) {r : Except EvmError (StepResult fork Nat)}
    (hstep : step fork evm = r) (h : StepFails r) : Safe bound runChild Q evm := by
  subst hstep
  rcases h with ⟨e, he⟩ | ⟨b, hb, hbr, hbe⟩
  · exact Safe.of_step_error running he
  · exact Safe.of_stepBy (.step (.next running hb)) (Safe.of_failed ⟨hbr, hbe⟩)

/-- A step that sends a message, from a caller that resumes with the output range `(o, osz)`: a run
that ends with no error goes through a frame that resumes from a frame that ends the message and
meets the runner's assumption. -/
theorem Safe.of_call {C : Evm fork Nat → Message fork → Evm fork Nat → Prop}
    {Q : Evm fork Nat → Prop} {evm caller : Evm fork Nat} {msg : Message fork} {o osz : U256}
    (running : evm.running = true)
    (sent : step fork evm = .ok (.child caller msg (resumeCall fork caller 0 o osz)))
    (hlen : caller.stack.val.length < STACK_LIMIT) (meets : Meets C runChild)
    (h : ∀ child, C caller msg child → ∀ after : Evm fork Nat,
      after.code = caller.code → after.validJumpDestinations = caller.validJumpDestinations →
      after.message = caller.message → after.pc = caller.pc + 1 →
      after.stack.val = (if child.error.isNone then 1 else 0) :: caller.stack.val →
      after.memory = memoryWrite caller.memory o.toNat
        (child.output.extract 0 (min osz.toNat child.output.size)) →
      after.running = caller.running → after.error = caller.error →
      after.output = caller.output → after.state = child.state →
      after.substate = (incorporateChild fork caller child).substate →
      after.returnData = child.output → Safe bound runChild Q after) :
    Safe bound runChild Q evm := by
  intro within last hrun hok
  have lt : msg.gas < bound := by
    have := (step_decreases fork running sent).1
    omega
  cases ran : runChild caller msg lt with
  | error e =>
    rw [runFrame_of_runChild_eq_error running sent lt ran] at hrun
    cases hrun
  | ok child =>
    obtain ⟨after, hres, a1, a2, a3, a4, a5, a6, -, a8, a9, ao, a10, a11, a12⟩ :=
      resumeCall_eq (child := child.1) (o := o) (osz := osz) hlen
    exact Safe.of_stepBy (.child running sent lt ran hres)
      (h child.1 (meets.ok caller msg lt child ran) after a1 a2 a3 a4 a5 a6 a8 a9 ao
        (a10.trans (state_incorporateChild caller child.1)) a11 a12) within last hrun hok

end BytecodeLogic
