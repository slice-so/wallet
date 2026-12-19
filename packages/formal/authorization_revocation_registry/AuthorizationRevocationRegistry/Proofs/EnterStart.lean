import AuthorizationRevocationRegistry.Proofs.Steps

/-!
# The dispatcher and its gas to each function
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

/-- The first instruction of each function. -/
def entryPc (sel : Nat) : Nat :=
  if sel = CURRENT_EPOCH_SELECTOR then 0x89
  else if sel = ADVANCE_EPOCH_SELECTOR then 0xe6
  else if sel = REVOKE_BY_SIG_SELECTOR then 0xee
  else if sel = EIP712_DOMAIN_SELECTOR then 0x103
  else if sel = REVOKE_TYPEHASH_SELECTOR then 0x1a7
  else if sel = REVOKE_SELECTOR then 0x1dc
  else if sel = STATUS_SELECTOR then 0x1ef
  else 0x26d

/-- The eight selectors. -/
def SELECTORS : List Nat :=
  [CURRENT_EPOCH_SELECTOR, ADVANCE_EPOCH_SELECTOR, REVOKE_BY_SIG_SELECTOR, EIP712_DOMAIN_SELECTOR,
    REVOKE_TYPEHASH_SELECTOR, REVOKE_SELECTOR, STATUS_SELECTOR, REVOKED_SELECTOR]

/-- The prelude costs 74, the split 22, each comparison 22 and the low branch one more. -/
def enterGas (sel : Nat) : Nat :=
  if sel = CURRENT_EPOCH_SELECTOR then 119
  else if sel = ADVANCE_EPOCH_SELECTOR then 141
  else if sel = REVOKE_BY_SIG_SELECTOR then 163
  else if sel = EIP712_DOMAIN_SELECTOR then 185
  else if sel = REVOKE_TYPEHASH_SELECTOR then 118
  else if sel = REVOKE_SELECTOR then 140
  else if sel = STATUS_SELECTOR then 162
  else 184

/-- The selector left by SHR after the length test on the EVM word. -/
theorem readSelector (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    (hsize : 4 ≤ (w message.data.size).toNat) (hg : 74 ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Known CODE message 0x1e [w (selector message.data)] 96 [(64, wordBytes (w 128))]
        (gas - 74) state substate .empty) := by
  have ht : lessThan (w message.data.size) (w 4) = 0 := by
    simp only [lessThan, show (w 4).toNat = 4 by decide, ite_eq_right (Nat.not_lt.mpr hsize)]
  have hs : beAt message.data 0 32 /
      26959946667150639794667015087019630673637144422540572481103610249216 =
      selector message.data := beAt_div message.data 0 4 28
  gstep; gstep; gstep; gstep; gstep; gstep
  rw [hv]
  ggoto [ht]
  cnorm [hs]
  exact Triple.of_imp fun _ h => h

end AuthorizationRevocationRegistry
