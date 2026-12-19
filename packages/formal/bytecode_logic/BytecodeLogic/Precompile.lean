import BytecodeLogic.Call

/-!
# Calls to precompiles

`HoareUnder` lets a run abort on any message whose runner fails, without saying which. The triples
here are `HoareOn` triples whose runner may fail only on a message to a precompile that moves no
value (`ToPrecompile`), and `processRunner` never fails on such a message
(`not_failsOn_processRunner`). `callKindPrecompile_on` is a call to a precompile in that form. The
precompile ECRECOVER, at address 1, runs with 3000 gas and returns 0 or 32 bytes.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts

variable {fork : Fork}

/-- A message to a precompile of the transaction that moves no value. -/
def ToPrecompile (_caller : Evm fork Nat) (msg : Message fork) : Prop :=
  msg.target.isSome = true ∧ (∃ address, precompileAddress fork msg = some address) ∧
    ¬(msg.shouldTransferValue = true ∧ msg.value ≠ 0)

/-- The runner of `processMessage` never fails on a message to a precompile that moves no value:
the message ends where the precompile stops. -/
theorem not_failsOn_processRunner {bound : Nat} {evm : Evm fork Nat} :
    ¬FailsOn ToPrecompile bound (processRunner fork bound) evm := by
  rintro ⟨-, caller, msg, resume, -, ⟨ht, ⟨address, ha⟩, hv⟩, lt, e, he⟩
  obtain ⟨target, htarget⟩ := Option.isSome_iff_exists.mp ht
  simp only [processRunner, htarget] at he
  have h := processMessage_map_val_precompile (fork := fork) (Meter := Nat)
    (message := msg) (state := caller.state) (substate := caller.substate.child)
    (meter := GasMeter.start msg.gas msg.reservoir)
    (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start (Meter := Nat) _ _))
    (.inl ⟨hv, rfl, rfl⟩) ha
  rw [he] at h
  cases h

/-- A precompile that succeeds on the data and gas of its message stops with its output. -/
theorem precompileEnd_ok {msg : Message fork} {entry : TransactionState}
    {entrySubstate : Substate} {address : Nat} {output : ByteArray}
    (enabled : msg.disablePrecompiles = false)
    (runs : Precompiles.run fork address msg.data msg.gas = some (.ok output)) :
    precompileEnd fork address (startFrame msg entry entrySubstate msg.gas) =
      { startFrame msg entry entrySubstate msg.gas with
        gas := msg.gas - (Precompiles.price fork address msg.data).getD 0, output,
        running := false } := by
  have room : ¬msg.gas < (Precompiles.price fork address msg.data).getD 0 := by
    obtain ⟨cost, hcost, enough⟩ := Precompiles.run_ok_price runs
    simpa [hcost] using enough
  simp [runPrecompile, startFrame, enabled, GasMeter.gasLeft, GasMeter.charge, runs, room]

variable {code : ByteArray} {message : Message fork} {pc : Nat} {memory : ByteArray} {gas : Nat}
  {state : TransactionState} {substate : Substate} {returnData : ByteArray}

/-- EthLib's `callKindPrecompile`, as a triple whose runner may fail only on the message of the
call, which goes to a precompile and moves no value. -/
theorem callKindPrecompile_on (hfork : .berlin ≤ fork) {kind : CallKind} {byte : UInt8} {op : Op}
    {asked to inputStart inputSize outputStart outputSize : U256} {rest : List U256}
    {calleeCode : ByteArray} {mapped : Address} {output : ByteArray}
    (hlt : pc < code.size) (hbyte : code[pc] = byte) (decoded : Op.ofByte fork byte = some op)
    (hnone : instruction (Meter := Nat) fork op = none)
    (hrun : messageInstruction (Meter := Nat) fork op = some (callStep kind))
    (hcode : state.getCode (state.getAccount (toAddressMasked to)).codeHash = .ok calleeCode)
    (hdel : .pectra ≤ fork → delegatedAddress calleeCode = none)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hgas : (callBaseCost fork (decide (toAddressMasked to ∉ substate.accessedAddresses))) +
      (extendMemory memory.size [(inputStart, inputSize), (outputStart, outputSize)]).cost ≤
        gas)
    (hmap : message.txEnv.precompiles (toAddressMasked to) = some mapped)
    (hadded : Precompiles.isPrecompile fork mapped.toU256.toNat = true) :
    let expand := extendMemory memory.size [(inputStart, inputSize), (outputStart, outputSize)]
    let call := messageCallGas fork 0 asked.toNat gas expand.cost
      (callBaseCost fork (decide (toAddressMasked to ∉ substate.accessedAddresses)))
    let data := memoryReadBytes (memoryExtend memory expand.expandBy) inputStart.toNat
      inputSize.toNat
    let price := (Precompiles.price fork mapped.toU256.toNat data).getD 0
    Precompiles.run fork mapped.toU256.toNat data call.subCall = some (.ok output) →
    HoareOn fork RunsPrecompile ToPrecompile
      (At code message pc (asked :: to :: ((if kind.sendsValue then [0] else []) ++
          inputStart :: inputSize :: outputStart :: outputSize :: rest))
        memory gas state substate returnData)
      fun after => ∃ caller msg, CallSends kind message memory gas state substate asked to
          inputStart inputSize outputStart outputSize calleeCode none caller msg ∧
        let child : Evm fork Nat :=
          { startFrame msg (startState fork msg caller.state) caller.substate.child msg.gas with
            gas := msg.gas - price, output, running := false }
        At code message (pc + 1) (1 :: rest)
          (memoryWrite (memoryExtend memory expand.expandBy) outputStart.toNat
            (output.extract 0 (min outputSize.toNat output.size)))
          (gas - (call.cost + expand.cost) + (call.subCall - price))
          (incorporateChild fork caller child).state (incorporateChild fork caller child).substate
          output after := by
  intro expand call data price ran
  have route := callKindRoute (route := none) (callee := RunsPrecompile) (asked := asked)
    (rest := rest) (returnData := returnData) hfork hlt hbyte decoded hnone hrun hcode hdel hdepth
    (by simpa only [routeCost, Nat.add_zero] using hgas)
  -- The message of the call goes to the precompile that the transaction maps `to` to.
  have precompile : ∀ msg : Message fork, msg.codeAddress = some (routeAddr (toAddressMasked to)
      none) → msg.txEnv = message.txEnv → precompileAddress fork msg = some mapped.toU256.toNat :=
    fun msg hca htx => precompileAddress_of_precompiles (code := toAddressMasked to)
      (by simp [hca, routeAddr]) (by rw [htx]; exact hmap) hadded
  refine (route.mono ?_).consequence (fun _ h => h) ?_
  · intro caller msg sends
    obtain ⟨-, -, -, -, -, -, msgTarget, msgCodeAddress, -, -, -, msgValue, msgTransfers, -, -, -,
      msgTx⟩ := sends
    refine ⟨by simp [msgTarget], ⟨_, precompile msg msgCodeAddress msgTx⟩, ?_⟩
    rw [msgValue, msgTransfers]
    cases kind <;> simp
  rintro after ⟨caller, msg, child, sends, hcallee, -, hat⟩
  refine ⟨caller, msg, sends, ?_⟩
  obtain ⟨-, -, msgGas, -, -, -, msgTarget, msgCodeAddress, -, msgDisabled, msgData, msgValue,
    msgTransfers, -, -, -, msgTx⟩ := sends
  have still : ¬(msg.shouldTransferValue = true ∧ msg.value ≠ 0) := by
    rw [msgValue, msgTransfers]
    cases kind <;> simp
  have ended := hcallee _ (by simp [msgTarget]) (precompile msg msgCodeAddress msgTx) _ _
    (.inl ⟨still, rfl, rfl⟩)
  subst ended
  simp only [routeCost, Nat.add_zero] at msgGas hat
  have runs : Precompiles.run fork mapped.toU256.toNat msg.data msg.gas = some (.ok output) := by
    rw [msgData, msgGas]
    exact ran
  rw [precompileEnd_ok msgDisabled runs, msgData] at hat
  simp only [rollbackOnError, startFrame, Option.isSome_none, Bool.false_eq_true,
    ite_false, Option.isNone_none, ite_true] at hat ⊢
  rw [msgGas] at hat ⊢
  exact hat

/-! ## ECRECOVER -/

/-- Facts of the precompile at address 1. -/
theorem address1_toNat : (toAddressMasked 1).toU256.toNat = 1 := by decide

theorem isPrecompile_one : Precompiles.isPrecompile fork 1 = true := by
  simp [Precompiles.isPrecompile, Precompiles.addedAt, Fork.frontier_le]

theorem run_one_ok {data : ByteArray} {n : Nat} (h : 3000 ≤ n) :
    Precompiles.run fork 1 data n = some (.ok (Precompiles.Ecrecover.compute data)) := by
  simp [Precompiles.run, isPrecompile_one, Precompiles.Ecrecover.ecrecover, Precompiles.Ecrecover.GAS_ECRECOVER,
    Nat.not_lt.mpr h, Except.mapError]

theorem price_one {data : ByteArray} : (Precompiles.price fork 1 data).getD 0 = 3000 := by
  simp [Precompiles.price, isPrecompile_one, Precompiles.Ecrecover.GAS_ECRECOVER]

/-- ECRECOVER returns 32 bytes or none. -/
theorem compute_size (data : ByteArray) :
    (Precompiles.Ecrecover.compute data).size = 0 ∨
      (Precompiles.Ecrecover.compute data).size = 32 := by
  unfold Precompiles.Ecrecover.compute Precompiles.Ecrecover.output
  split
  · split
    · right
      simp [ByteArray.size]
    · left
      rfl
  · left
    rfl

end BytecodeLogic
