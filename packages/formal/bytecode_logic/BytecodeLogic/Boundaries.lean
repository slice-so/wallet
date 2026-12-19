import BytecodeLogic.Bytes

namespace BytecodeLogic

open EthLib.Base (byteAtOrZero)
open EthLib.Execution.Evm

variable {code other : ByteArray} {start pc target : Nat}

/-- A later opcode cannot lie inside the current instruction's data. -/
theorem boundary_separation (h : BoundaryFrom code start pc)
    (ht : BoundaryFrom code start target) (hlt : pc < target) :
    nextOpcode code pc ≤ target := by
  induction h with
  | here =>
    cases ht with
    | here => omega
    | step _ rest => exact rest.bounds.1
  | step _ rest ih =>
    cases ht with
    | here => have := rest.bounds; have := lt_nextOpcode code target; omega
    | step _ tail => exact ih tail hlt

private theorem extendBoundary (h : BoundaryFrom code start pc)
    (hlt : nextOpcode code pc < code.size) :
    BoundaryFrom code start (nextOpcode code pc) := by
  induction h with
  | here hs => exact .step hs (.here hlt)
  | step hs _ ih => exact .step hs (ih hlt)

/-- Changing only immediate data preserves the scan, including when a new byte is JUMPDEST. -/
theorem jumpDest_eq_of_opcode_bytes (size : other.size = code.size)
    (bytes : ∀ i, BoundaryFrom code 0 i → byteAtOrZero other i = byteAtOrZero code i)
    (i : Nat) :
    isValidJumpDest (validJumpDestinations other) i =
      isValidJumpDest (validJumpDestinations code) i := by
  have scan (fuel start : Nat) (reach : start < code.size → BoundaryFrom code 0 start) :
      opcodePositionsFrom other fuel start = opcodePositionsFrom code fuel start := by
    induction fuel generalizing start with
    | zero => rfl
    | succ fuel ih =>
      rw [opcodePositionsFrom, opcodePositionsFrom, size]
      split
      · next hs =>
        have step : nextOpcode other start = nextOpcode code start := by
          rw [nextOpcode_eq, nextOpcode_eq, bytes start (reach hs)]
        rw [step, ih _ (extendBoundary (reach hs))]
      · rfl
  have positions : opcodePositions other = opcodePositions code := by
    unfold opcodePositions
    rw [size, scan _ _ BoundaryFrom.here]
  apply Bool.eq_iff_iff.mpr
  rw [isValidJumpDest_iff, isValidJumpDest_iff, positions]
  exact and_congr_right fun h => by rw [bytes i (mem_opcodePositions_iff.mp h)]

end BytecodeLogic
