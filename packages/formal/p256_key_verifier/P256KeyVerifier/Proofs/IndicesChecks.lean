import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Proofs.Shapes

/-!
# The length checks of _indicesAreSafe after the literal allocations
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

local macro "indices_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

-- Three calls of the checked subtraction share the epilogue at 0x4d5.
set_option maxHeartbeats 3200000 in
/-- The guarded subtractions at 0x8bb return true exactly when the client data has 80 bytes
or more, for a response type at index one. -/
theorem indices_checks (hfork : .fusaka ≤ fork) {n size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hn : n < 2 ^ 64) (hroom : rest.length + 13 ≤ 1024) (hg : 341 ≤ g) :
    HoareGA fork
      (Known CODE message 0x8bb (w 56 :: 0 :: w 21 :: 0 :: w 1 :: w n :: 1528#256 :: rest)
        size facts g state substate rd)
      (fun evm => ∃ g', g - 341 ≤ g' ∧
        Known CODE message 0x5f8 (w (boolNat (decide (80 ≤ n))) :: rest)
          size facts g' state substate rd evm) := by
  by_cases h21 : n < 21
  · indices_until 1528
    simp only [boolNat, decide_eq_true_eq, ite_eq_right (by omega : ¬80 ≤ n)]
    exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩
  indices_until 2258
  by_cases h22 : n = 21
  · indices_until 1528
    simp only [boolNat, decide_eq_true_eq, ite_eq_right (by omega : ¬80 ≤ n)]
    exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩
  by_cases h56 : n ≤ 56
  · indices_until 1528
    simp only [boolNat, decide_eq_true_eq, ite_eq_right (by omega : ¬80 ≤ n)]
    exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩
  indices_until 1528
  by_cases h80 : 80 ≤ n
  · cnorm [boolNat, decide_eq_true_eq]
    exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩
  · cnorm [boolNat, decide_eq_true_eq]
    exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

end P256KeyVerifier
