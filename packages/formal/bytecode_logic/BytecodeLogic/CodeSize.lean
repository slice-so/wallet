import BytecodeLogic.Frames
import BytecodeLogic.Safe

/-!
# EXTCODESIZE on known frames

The account lookup succeeds independently of gas. The access may be warm or cold.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork} {code : ByteArray} {message : Message fork} {pc size gas : Nat}
  {facts : List (Nat × ByteArray)} {state : State.TransactionState} {substate : Substate}
  {rd c : ByteArray} {addr : U256} {rest : List U256} {cold : Bool}

theorem externalBaseCost_le (hf : .berlin ≤ fork) (cold : Bool) :
    externalBaseCost fork cold ≤ 3100 := by
  have hb : fork ≥ .berlin := hf
  simp only [externalBaseCost, hb, ite_true, accountAccessCost, gasSchedule, WARM_ACCESS]
  repeat' first | split | decide

/-- EXTCODESIZE records the read, warms the address and keeps all memory facts. -/
theorem extcodesize_knownGA (hf : .berlin ≤ fork) (hlt : pc < code.size)
    (hbyte : code[pc] = 0x3b)
    (hc : state.getCode (state.getAccount (toAddressMasked addr)).codeHash = .ok c)
    (ht : decide (toAddressMasked addr ∉ substate.accessedAddresses) = cold)
    (hg : externalBaseCost fork cold ≤ gas) :
    HoareGA fork (Known code message pc (addr :: rest) size facts gas state substate rd)
      (Known code message (pc + 1) (w c.size :: rest) size facts
        (gas - externalBaseCost fork cold) (state.recordAccountRead (toAddressMasked addr))
        { substate with
          accessedAddresses := substate.accessedAddresses.insert (toAddressMasked addr) } rd) := by
  apply Known.of_atGA
  intro memory
  apply Triple.of_step
  rintro evm ⟨he, hj, hm, hp, hs, hmem, hgas, hr, herr, hout, hstate, hsub, hrd⟩
  have lt : evm.pc < evm.code.size := by rw [he, hp]; exact hlt
  have dec : Op.ofByte fork evm.code[evm.pc] = some .extcodesize := by
    simp only [he, hp, hbyte]
    exact ofByte_of_decode rfl (Fork.frontier_le _)
  have run : instruction (Meter := Nat) fork .extcodesize = some extcodesizeStep := rfl
  have found : accountCode evm (toAddressMasked addr) = .ok c := by
    simp [accountCode, hstate, hc, Except.mapError]
  have ok : ∃ after, extcodesizeStep evm = .ok after ∧
      At code message (pc + 1) (w c.size :: rest) memory
        (gas - externalBaseCost fork cold) (state.recordAccountRead (toAddressMasked addr))
        { substate with
          accessedAddresses := substate.accessedAddresses.insert (toAddressMasked addr) } rd
        after := by
    rw [extcodesizeStep_of_accountCode hs found]
    simp only [accessAddress, hf, ↓reduceIte, hsub, ht, hgas, charge_nat hg]
    exact ⟨_, rfl, he, hj, hm, by simp [hp], rfl, hmem, rfl, hr, herr, hout, by simp [hstate],
      by simp, hrd⟩
  obtain ⟨after, ha, post⟩ := ok
  refine ⟨after, ⟨⟨Step.of_instruction hr lt dec run ha, gasMono_of_run lt dec run
    runMono_extcodesize⟩, ?_⟩, post⟩
  · rintro k low rfl
    rw [step_of_instruction (evm := low) lt dec run]
    apply NoAbort.map
    rw [extcodesizeStep_of_accountCode (evm := low) hs found]
    apply NoAbort.map
    simp only [GasMeter.charge]
    split
    · intro e h
      cases h
      rfl
    · exact NoAbort.ok _
/-- EXTCODESIZE over ordinary steps. -/
theorem extcodesize_known (hf : .berlin ≤ fork) (hlt : pc < code.size)
    (hbyte : code[pc] = 0x3b)
    (hc : state.getCode (state.getAccount (toAddressMasked addr)).codeHash = .ok c)
    (ht : decide (toAddressMasked addr ∉ substate.accessedAddresses) = cold)
    (hg : externalBaseCost fork cold ≤ gas) :
    Hoare fork (Known code message pc (addr :: rest) size facts gas state substate rd)
      (Known code message (pc + 1) (w c.size :: rest) size facts
        (gas - externalBaseCost fork cold) (state.recordAccountRead (toAddressMasked addr))
        { substate with
          accessedAddresses := substate.accessedAddresses.insert (toAddressMasked addr) } rd) :=
  (extcodesize_knownGA hf hlt hbyte hc ht hg).toG.toHoare

/-- A missing code entry blocks every successful run through EXTCODESIZE. -/
theorem extcodesize_missing {bound : Nat} {runner : MessageRunner fork Nat bound}
    {Q : Evm fork Nat → Prop} {evm : Evm fork Nat} {err : State.StateError}
    (hlt : pc < code.size) (hb : code[pc] = 0x3b)
    (miss : state.getCode (state.getAccount (toAddressMasked addr)).codeHash = .error err)
    (hk : Known code message pc (addr :: rest) size facts gas state substate rd evm) :
    Safe bound runner Q evm := by
  obtain ⟨⟨he, -, -, hp, h, -, -, hr, -, -, hs, -⟩, -⟩ := hk
  have lt : evm.pc < evm.code.size := by rw [he, hp]; exact hlt
  have dec : Op.ofByte fork evm.code[evm.pc] = some .extcodesize := by
    simp only [he, hp, hb]
    exact ofByte_of_decode rfl (Fork.frontier_le _)
  have run : instruction (Meter := Nat) fork .extcodesize = some extcodesizeStep := rfl
  have fail : ∃ e, extcodesizeStep evm = .error e := by
    have hstack : evm.stack = ⟨addr :: rest, h ▸ evm.stack.property⟩ := Subtype.ext h
    obtain ⟨accessed, hacc⟩ := accessAddress_snd
      { evm with stack := ⟨rest, by
          have := evm.stack.property; rw [h] at this; simp at this; omega⟩ }
      (toAddressMasked addr)
    simp only [extcodesizeStep, popWord, chargeGas, recordAccountRead, pushWord, advance, hstack,
      Stack.pop]
    simp only [bind, Except.bind, pure, Except.pure, hacc]
    rcases hc : GasMeter.charge _ _ with _ | _ <;>
      simp [accountCode, hs, miss, Except.mapError]
  obtain ⟨e, he⟩ := fail
  exact Safe.of_step_error hr (by rw [step_of_instruction lt dec run, he]; rfl)

end BytecodeLogic
