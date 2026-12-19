import BytecodeLogic.Writes

/-!
# Single-byte stores

MSTORE8 preserves gas monotonicity and writes the low byte within a known frame.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork} {code : ByteArray} {message : Message fork} {pc size gas : Nat}
  {memory : ByteArray} {state : State.TransactionState} {substate : Substate}
  {returnData : ByteArray} {facts : List (Nat × ByteArray)}

private theorem runMono_mstore8 : RunMono (fork := fork) mstore8Step := by
  intro evm k
  rcases hs : evm.stack with ⟨_ | ⟨x, _ | ⟨y, rest⟩⟩, hp⟩
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [mstore8Step, popWord, Stack.pop, hs, bind, Except.bind]
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [mstore8Step, popWord, Stack.pop, hs, bind, Except.bind, pure, Except.pure]
  · have h : evm.stack.val = x :: y :: rest := by rw [hs]
    rw [mstore8Step_cons h, mstore8Step_cons (evm := addGas k evm) h]
    exact follows_map_charge fun _ => rfl

private theorem noAbort_mstore8 (evm : Evm fork Nat) : NoAbort (mstore8Step evm) :=
  NoAbort.bind (errorsMeet_popWord _) fun _ =>
    NoAbort.bind (errorsMeet_popWord _) fun _ =>
      NoAbort.bind (errorsMeet_chargeGasAndMemory _ _ _) fun _ => NoAbort.ok _

private theorem mstore8GA {start value : U256} {rest : List U256}
    (hlt : pc < code.size)
    (hbyte : code[pc] = 0x53)
    (hgas : 3 + (extendMemory memory.size [(start, 1)]).cost ≤ gas) :
    HoareGA fork (At code message pc (start :: value :: rest) memory gas state substate returnData)
      (At code message (pc + 1) rest
        (memoryWrite (memoryExtend memory (extendMemory memory.size [(start, 1)]).expandBy)
          start.toNat ⟨#[UInt8.ofNat value.toNat]⟩)
        (gas - (3 + (extendMemory memory.size [(start, 1)]).cost))
        state substate returnData) := by
  apply At.ruleGA hlt hbyte (ofByte_of_decode (op := .mstore8) rfl (Fork.frontier_le _))
    instruction_mstore8 runMono_mstore8 noAbort_mstore8
  rintro evm ⟨hcode, hj, hm, hpc, hst, hmem, hg, hrun, herr, hout, hs, hss, hrd⟩
  subst hmem hg
  have hcost : OPCODE_MSTORE8_BASE = 3 := rfl
  rw [mstore8Step_cons hst]
  dsimp only
  rw [hcost, charge_nat hgas]
  exact ⟨_, rfl, hcode, hj, hm, by simp [hpc], rfl, rfl, rfl, hrun, herr, hout, hs, hss, hrd⟩

private theorem mstore8_knownGA {start value : U256} {rest : List U256} (hlt : pc < code.size)
    (hbyte : code[pc] = 0x53) (hgas : 3 + (extendMemory size [(start, 1)]).cost ≤ gas) :
    HoareGA fork (Known code message pc (start :: value :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) rest (size + (extendMemory size [(start, 1)]).expandBy)
        ((start.toNat, ⟨#[UInt8.ofNat value.toNat]⟩) :: keep start.toNat 1 facts)
        (gas - (3 + (extendMemory size [(start, 1)]).cost)) state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  rw [← hsize] at hgas
  obtain ⟨after, hreach, hat'⟩ := mstore8GA hlt hbyte hgas evm hat
  rw [hsize] at hat'
  exact ⟨after, hreach, known_of_write (by decide) rfl (List.mem_singleton_self _) hsize hmod
    hall hat'⟩

/-- A store inside memory costs three gas and keeps all disjoint facts. -/
theorem mstore8_inGA {start value : U256} {rest : List U256} (hlt : pc < code.size)
    (hbyte : code[pc] = 0x53) (hin : start.toNat + 1 ≤ size) (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (start :: value :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) rest size ((start.toNat, ⟨#[UInt8.ofNat value.toNat]⟩) ::
          keep start.toNat 1 facts)
        (gas - 3) state substate returnData) := by
  have he : extendMemory size [(start, (1 : U256))] = ⟨0, 0⟩ := extendMemory_of_le hin
  have h := mstore8_knownGA (start := start) (value := value) (rest := rest) (facts := facts)
    (size := size) (state := state) (substate := substate) (returnData := returnData)
    (message := message) (gas := gas) hlt hbyte (by rw [he]; exact hgas)
  rw [he] at h
  simpa using h

/-- The four scratch bytes form one contiguous fact. -/
theorem join_four_bytes {M : ByteArray} {a b c d : UInt8}
    (ha : Holds M 0 ⟨#[a]⟩) (hb : Holds M 1 ⟨#[b]⟩)
    (hc : Holds M 2 ⟨#[c]⟩) (hd : Holds M 3 ⟨#[d]⟩) :
    Holds M 0 ⟨#[a, b, c, d]⟩ := by
  exact ((ha.append hb).append hc).append hd

end BytecodeLogic
