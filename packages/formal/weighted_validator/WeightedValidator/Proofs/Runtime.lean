import WeightedValidator.Code
import BytecodeLogic.Boundaries

namespace WeightedValidator

open EthLib.Base (byteAtOrZero)
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables}

theorem runtimeSize : (codeWith imm).size = CODE_SIZE := by
  simp [codeWith, ByteArray.size]

private theorem arrayByte {n : Nat} (f : Fin n → UInt8) (i : Nat)
    (hi : i < (⟨Array.ofFn f⟩ : ByteArray).size) :
    (⟨Array.ofFn f⟩ : ByteArray)[i] = f ⟨i, by simpa [ByteArray.size] using hi⟩ :=
  show (Array.ofFn f)[i]'(by simpa [ByteArray.size] using hi) = _ from Array.getElem_ofFn ..

theorem fixedByte {i : Nat} (hi : i < (codeWith imm).size)
    (a : i < 11191 ∨ 11222 < i) (b : i < 11224 ∨ 11255 < i)
    (c : i < 11259 ∨ 11290 < i) (d : i < 11339 ∨ 11370 < i)
    (e : i < 11377 ∨ 11408 < i) :
    (codeWith imm)[i] = NatCode.natByte CODE_NAT CODE_SIZE i := by
  unfold codeWith
  refine Eq.trans (arrayByte _ i hi) ?_
  simp only [patchWord, cachedDomainSeparatorOffset, cachedThisOffset, cachedChainIdOffset,
    cachedNameHashOffset, cachedVersionHashOffset]
  simp only [show ¬ (11191 ≤ i ∧ i < 11191 + 32) by omega,
    show ¬ (11224 ≤ i ∧ i < 11224 + 32) by omega,
    show ¬ (11259 ≤ i ∧ i < 11259 + 32) by omega,
    show ¬ (11339 ≤ i ∧ i < 11339 + 32) by omega,
    show ¬ (11377 ≤ i ∧ i < 11377 + 32) by omega, ↓reduceIte]

/-- All instructions used by the message and entry proofs lie outside the cache region. -/
theorem runtimeByte {i : Nat} (hi : i < (codeWith imm).size) (h : i < 11191 ∨ 11408 < i) :
    (codeWith imm)[i] = NatCode.natByte CODE_NAT CODE_SIZE i :=
  fixedByte hi (by omega) (by omega) (by omega) (by omega) (by omega)

theorem fixedPush {pc k : Nat}
    (a : pc + k < 11191 ∨ 11222 ≤ pc) (b : pc + k < 11224 ∨ 11255 ≤ pc)
    (c : pc + k < 11259 ∨ 11290 ≤ pc) (d : pc + k < 11339 ∨ 11370 ≤ pc)
    (e : pc + k < 11377 ∨ 11408 ≤ pc)
    (fit : pc + k < 15703) :
    pushData (codeWith imm) pc k = pushData CODE pc k := by
  unfold pushData
  rw [bufferRead_eq, bufferRead_eq]
  apply congrArg (BitVec.ofNat 256)
  apply congrArg EthLib.Base.ByteOrder.ofBE
  refine List.map_congr_left fun j hj => ?_
  have hj := List.mem_range.mp hj
  rw [CODE, NatCode.byteAtOrZero_ofNat]
  unfold byteAtOrZero
  rw [dite_eq_left (show pc + 1 + j < (codeWith imm).size by rw [runtimeSize, CODE_SIZE]; omega)]
  exact fixedByte _ (by omega) (by omega) (by omega) (by omega) (by omega)

theorem runtimePush {pc k : Nat} (h : pc + k < 11191 ∨ 11408 < pc)
    (fit : pc + k < 15703) :
    pushData (codeWith imm) pc k = pushData CODE pc k :=
  fixedPush (by omega) (by omega) (by omega) (by omega) (by omega) fit

private theorem outsidePush {pc i : Nat} (hi : BoundaryFrom CODE 0 i)
    (bound : pc < CODE_SIZE) (walk : NatCode.walk CODE_NAT CODE_SIZE CODE_SIZE 0 pc = true)
    (next : NatCode.nextPc CODE_NAT CODE_SIZE pc = pc + 33) :
    i < pc + 1 ∨ pc + 32 < i := by
  have hp := NatCode.boundaryFrom_of_walk _ _ _ bound _ _ walk
  by_cases lt : pc < i
  · have sep := boundary_separation hp hi lt
    rw [NatCode.nextOpcode_ofNat, next] at sep
    omega
  · omega

/-- The scan steps over each immutable as PUSH32 data regardless of its bytes. -/
theorem runtimeDest (i : Nat) :
    isValidJumpDest (validJumpDestinations (codeWith imm)) i =
      isValidJumpDest (validJumpDestinations CODE) i := by
  refine jumpDest_eq_of_opcode_bytes (by rw [runtimeSize, CODE, NatCode.size_ofNat]) ?_ i
  intro j hj
  have lt := hj.bounds.2
  rw [CODE, NatCode.size_ofNat] at lt
  have h : j < (codeWith imm).size := by rw [runtimeSize]; exact lt
  rw [CODE, NatCode.byteAtOrZero_ofNat]
  unfold byteAtOrZero
  rw [dite_eq_left h]
  exact fixedByte h
    (outsidePush (pc := 11190) hj (by decide) (by decide +kernel) (by decide))
    (outsidePush (pc := 11223) hj (by decide) (by decide +kernel) (by decide))
    (outsidePush (pc := 11258) hj (by decide) (by decide +kernel) (by decide))
    (outsidePush (pc := 11338) hj (by decide) (by decide +kernel) (by decide))
    (outsidePush (pc := 11376) hj (by decide) (by decide +kernel) (by decide))

end WeightedValidator
