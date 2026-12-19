import BytecodeLogic.Copies
import BytecodeLogic.ByteStrings

/-!
# Appending call data in memory

A copy starting within memory preserves the ranges below it, even for an empty slice.
The word operations of a rounded allocation give the padded byte length.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

/-- The arithmetic of rounding a byte length up to a word. -/
theorem padded_mul_div {n : Nat} (hn : n + 31 < 2 ^ 256) :
    mul (div (w (n + 31)) 32#256) 32#256 = w (padded n) := by
  rw [div, ite_eq_right (by decide : (32#256) ≠ 0), w_toNat hn]
  change mul (w ((n + 31) / 32)) (w 32) = _
  rw [show padded n = (n + 31) / 32 * 32 by unfold padded; omega]
  exact (BitVec.ofNat_mul ..).symm

/-- A CALLDATACOPY whose destination follows the retained ranges. -/
theorem append_calldataGA {fork : Fork} {code : ByteArray} {message : Message fork}
    {pc size gas start off : Nat} {rest : List U256} {facts : List (Nat × ByteArray)}
    {state : State.TransactionState} {substate : Substate} {rd bytes : ByteArray}
    (hs : start < 2 ^ 255) (ho : off < 2 ^ 256) (hl : bytes.size < 2 ^ 255)
    (hin : start ≤ size) (hf : ∀ q ∈ facts, q.1 + q.2.size ≤ start)
    (hb : off + bytes.size ≤ message.data.size)
    (he : slice message.data off (off + bytes.size) = bytes)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x37)
    (hg : 3 + 3 * wordCount bytes.size + growth size (start + bytes.size) ≤ gas) :
    HoareGA fork
      (Known code message pc (w start :: w off :: w bytes.size :: rest)
        size facts gas state substate rd)
      (Known code message (pc + 1) rest (memSize size (start + bytes.size))
        ((start, bytes) :: facts)
        (gas - (3 + 3 * wordCount bytes.size + growth size (start + bytes.size)))
        state substate rd) := by
  by_cases hz : bytes.size = 0
  · simp only [hz, Nat.add_zero, memSize_of_le hin,
      show growth size start = 0 by simp [growth, memSize_of_le hin],
      show wordCount 0 = 0 by decide]
    refine Triple.seq (calldatacopy_zeroGA hlt hbyte (by omega)) ?_
    refine Triple.of_imp fun e hk => ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
    simp only [HoldsAll, List.forall_mem_cons]
    refine ⟨Holds.of_byteAtOrZero (by rw [hk.2.1, hz]; omega) ?_, hk.2.2.2⟩
    intro i hi
    omega
  · refine Triple.seq (calldatacopy_wGA (by omega) hs ho hl hlt hbyte hg) ?_
    rw [bufferRead_slice hb, he, keep_all_apart (fun q hq => .inl (hf q hq))]
    exact Triple.of_imp fun _ h => h

end BytecodeLogic
