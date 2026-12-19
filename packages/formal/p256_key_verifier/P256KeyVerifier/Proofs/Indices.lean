import BytecodeLogic.Copies
import P256KeyVerifier.Proofs.IndicesChecks
import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Proofs.Shapes

/-!
# The two literal allocations and the index check at 0x83c
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

local macro "lit_code" : tactic => `(tactic| evm_code [CODE, CODE_NAT, CODE_SIZE])

-- Both literal sites use the same allocation sequence with different immediates.
set_option maxHeartbeats 1800000 in
private theorem literal {m size g pc next len : Nat} {rest : List U256}
    {fs : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hpc : (pc = 0x83f ∧ next = 0x876 ∧ len = 21) ∨
      (pc = 0x87b ∧ next = 0x8b2 ∧ len = 13))
    (hm : 96 ≤ m) (hb : m + 64 < 2 ^ 32)
    (hf : ∀ q ∈ fs, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ m)
    (hroom : rest.length + 4 ≤ 1024) (hg : 53 + growth size (m + 64) ≤ g) :
    HoareGA fork
      (Known CODE message pc rest size ((64, wordBytes (w m)) :: fs) g state substate rd)
      (fun e => ∃ g', g - 53 - growth size (m + 64) ≤ g' ∧
        Known CODE message next (w len :: rest) (memSize size (m + 64))
          ((64, wordBytes (w (m + 64))) :: fs) g' state substate rd e) := by
  intro evm hk
  have hmod := hk.2.2.1
  have hsize : 96 ≤ size := by
    have h : Holds evm.memory 64 (wordBytes (w m)) := hk.2.2.2 _ List.mem_cons_self
    have := h.1
    rw [size_wordBytes, hk.2.1] at this
    exact this
  have hcost := growth_add (a := m + 32) (b := m + 64) hmod (by omega)
  have keep64 : keep 64 32 ((64, wordBytes (w m)) :: fs) = fs := by
    rw [keep_cons_in (by rw [size_wordBytes]; decide) (by decide)
      (by rw [size_wordBytes]; decide)]
    exact keep_all_apart fun q hq => .inr (hf q hq).1
  have keepM (a : Nat) (ha : m ≤ a) : keep a 32 fs = fs :=
    keep_all_apart fun q hq => .inl (Nat.le_trans (hf q hq).2 ha)
  revert hk evm
  rcases hpc with ⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩
  all_goals
    gstep; gstep; gstep; gstep; gstep; gstep
    cnorm [Nat.add_comm 64 m]
    refine Triple.seq (mstore_inGA (by lit_code) (by lit_code) hsize (by omega)) ?_
    simp only [BitVec.reduceToNat, keep64]
    gstep; gstep; gstep
    refine Triple.seq (mstore_wGA (by omega) (by lit_code) (by lit_code) (by omega)) ?_
    rw [keep_cons_before (by omega), keepM m (by omega)]
    gstep; gstep; gstep; gstep
    cnorm [Nat.add_comm 32 m]
    refine Triple.seq (mstore_wGA (by omega) (by lit_code) (by lit_code)
      (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
    rw [keep_cons_before (by omega), keep_cons_before (by omega), keepM _ (by omega),
      Nat.add_assoc m 32 32, memSize_grow hmod (by omega)]
    simp only [Nat.reduceAdd]
    gstep
    refine Triple.seq (mload_wGA (by omega) (by lit_code) (by lit_code)
      (List.mem_cons_of_mem _ List.mem_cons_self) (by omega)) ?_
    refine Triple.of_imp fun _ h => ⟨_, ?_, h.mono ?_⟩
    · omega
    · exact fun _ hq => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq)

/-- Two literal allocations, one checked addition and the index checks. -/
def INDICES_GAS : Nat := 141 + 54 + 341

-- The two instantiations of the allocation triple compose across the checked addition.
set_option maxHeartbeats 1400000 in
/-- With the type at index one, 0x83c tests for at least 80 bytes. It advances the free
memory pointer by two literal allocations and preserves the other facts below it. -/
theorem indices_block (hfork : .fusaka ≤ fork) {m n size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hn : n < 2 ^ 64) (hm : 96 ≤ m) (hb : m + 128 < 2 ^ 32)
    (hf : Below m facts) (hroom : rest.length + 13 ≤ 1024)
    (hg : INDICES_GAS + growth size (m + 128) ≤ g) :
    HoareGA fork
      (Known CODE message 0x83c (1#256 :: w n :: 1528#256 :: rest) size facts g state substate rd)
      (fun e => ∃ g', g - INDICES_GAS - growth size (m + 128) ≤ g' ∧
        Known CODE message 0x5f8 (w (boolNat (decide (80 ≤ n))) :: rest)
          (memSize size (m + 128))
          ((64, wordBytes (w (m + 128))) :: facts.filter (fun q => 96 ≤ q.1))
          g' state substate rd e) := by
  intro evm hk
  have hmod := hk.2.2.1
  let fs := facts.filter (fun q => decide (96 ≤ q.1))
  have hs : ∀ q ∈ fs, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ m := by
    intro q hq
    obtain ⟨hq, ha⟩ := List.mem_filter.mp hq
    rcases hf.2 q hq with rfl | h
    · simp at ha
    · exact h
  have hk' := hk.mono (fewer := (64, wordBytes (w m)) :: fs) (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | hq
    · exact hf.1
    · exact (List.mem_filter.mp hq).1)
  have hc := growth_add (a := m + 64) (b := m + 128) hmod (by omega)
  unfold INDICES_GAS at hg ⊢
  clear hk
  revert hk' evm
  gstep; gstep; gstep
  refine Triple.seq (literal (.inl ⟨rfl, rfl, rfl⟩) hm (by omega) hs
    (by simp only [List.length_cons]; omega) (by omega)) ?_
  refine Triple.exists_pre fun g₁ => Triple.pure_pre fun hg₁ => ?_
  gstep; gstep; gstep; gstep
  refine Triple.seq (literal (m := m + 64) (.inr ⟨rfl, rfl, rfl⟩) (by omega) (by omega)
    (fun q hq => ⟨(hs q hq).1, by have := (hs q hq).2; omega⟩)
    (by simp only [List.length_cons]; omega)
    (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  refine Triple.exists_pre fun g₂ => Triple.pure_pre fun hg₂ => ?_
  simp only [Nat.add_assoc, Nat.reduceAdd] at hg₂ ⊢
  rw [memSize_grow hmod (by omega)]
  have hgas : 415 ≤ g₂ := by omega
  gstep; gstep; gstep; gstep; gstep
  gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep
  gstep; gstep; gstep; gstep; gstep; gstep
  refine Triple.seq (indices_checks hfork hn hroom (by omega)) ?_
  exact Triple.of_imp fun _ ⟨g', h, h'⟩ => ⟨g', by omega, h'⟩

end P256KeyVerifier
