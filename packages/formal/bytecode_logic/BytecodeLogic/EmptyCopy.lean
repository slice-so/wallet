import BytecodeLogic.PrecompileCall

/-!
# RETURNDATACOPY of no bytes

A copy of zero bytes of empty return data needs only its base charge, at any gas.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)

variable {fork : Fork}

/-- Copying empty return data either runs out of gas or pops the three operands. -/
theorem empty_copy_safe {bound : Nat} {runner : MessageRunner fork Nat bound}
    {Q : Evm fork Nat → Prop} {code : ByteArray} {size : Nat}
    {facts : List (Nat × ByteArray)} {message : Message fork}
    {pc gas : Nat} {rest : List U256} {state : TransactionState} {ss : Substate}
    {e : Evm fork Nat} (hf : .byzantium ≤ fork) (hlt : pc < code.size)
    (hb : code[pc] = 0x3e)
    (post : ∀ g next, Known code message (pc + 1) rest size facts g state ss .empty next →
      Safe bound runner Q next)
    (hk : Known code message pc (0 :: 0 :: 0 :: rest) size facts gas state ss .empty e) :
    Safe bound runner Q e := by
  by_cases hg : 3 ≤ gas
  · refine Safe.of_hoare (Known.of_at (pc' := pc + 1) (stack' := rest) (gas' := gas - 3)
      (state' := state) (substate' := ss) (returnData' := .empty) ?_) (post _) hk
    intro mem
    have copy := returndatacopy (memory := mem) (gas := gas) (returnData := .empty)
      (start := 0) (offset := 0) (size := 0) (rest := rest) (message := message)
      (state := state) (substate := ss) hf hlt hb (by decide)
      (by rw [extendMemory_of_length_eq_zero]; exact hg)
    rw [extendMemory_of_length_eq_zero] at copy
    simpa [memoryWrite, memoryReadBytes, memoryExtend, show wordCount 0 = 0 from rfl] using copy
  obtain ⟨hc, -, -, hp, hs, -, hgas, hr, -⟩ := hk.1
  have dec : Op.ofByte fork (0x3e : UInt8) = some .returndatacopy :=
    ofByte_of_decode rfl hf
  have stepEq := step_of_instruction (evm := e) (by rw [hc, hp]; exact hlt)
    (by simp only [hc, hp, hb]; exact dec) instruction_returndatacopy
  rw [returndatacopyStep_cons hs (by simp), hgas] at stepEq
  dsimp only at stepEq
  rw [extendMemory_of_length_eq_zero] at stepEq
  have low : GasMeter.charge gas 3 = .error .outOfGas := by
    simp [GasMeter.charge, Nat.lt_of_not_ge hg]
  rw [show GasCosts.OPCODE_RETURNDATACOPY_BASE +
    GasCosts.OPCODE_RETURNDATACOPY_PER_WORD * wordCount (0 : U256).toNat +
      (⟨0, 0⟩ : ExtendMemory).cost = 3 from rfl, low] at stepEq
  exact Safe.of_step_error (e := .outOfGas) hr stepEq

end BytecodeLogic
