import AuthorizationRevocationRegistry.Proofs.EnterStart

/-!
# The eight paths from the selector to the function entries
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {stopped : Evm fork Nat}

-- Each of the eight branches steps through up to five comparisons and jumps.
set_option maxHeartbeats 4000000 in
/-- The prelude and the dispatcher, to the function that the call data names. -/
theorem enter (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas sel : Nat}
    (hsize : 4 ≤ (w message.data.size).toNat) (hsel : selector message.data = sel)
    (hmem : sel ∈ SELECTORS)
    (hg : enterGas sel ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Known CODE message (entryPc sel) [w sel] 96 [(64, wordBytes (w 128))]
        (gas - enterGas sel) state substate .empty) := by
  simp only [SELECTORS, List.mem_cons, List.not_mem_nil, or_false] at hmem
  rcases hmem with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · change 119 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [CURRENT_EPOCH_SELECTOR]
  · change 141 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [ADVANCE_EPOCH_SELECTOR]
  · change 163 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [REVOKE_BY_SIG_SELECTOR]
  · change 185 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [EIP712_DOMAIN_SELECTOR]
  · change 118 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [REVOKE_TYPEHASH_SELECTOR]
  · change 140 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [REVOKE_SELECTOR]
  · change 162 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [STATUS_SELECTOR]
  · change 184 ≤ gas at hg
    refine Triple.seq (readSelector hfork hv hsize (by omega)) ?_
    rw [hsel]
    ggoto [REVOKED_SELECTOR]

end AuthorizationRevocationRegistry
