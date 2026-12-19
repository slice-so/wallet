import BytecodeLogic.ByteStrings
import AuthorizationRevocationRegistry.Proofs.EnterView
import AuthorizationRevocationRegistry.Gas

/-!
# The constant returned by `REVOKE_TYPEHASH()`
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

private theorem typehashBody (message : Message fork) :
    PureBody message REVOKE_TYPEHASH_SELECTOR 76 (word REVOKE_TYPEHASH) := by
  intro state substate gas hg
  change HoareGA fork (Known CODE message 0x1a7 [w REVOKE_TYPEHASH_SELECTOR] 96
    [(64, wordBytes 128#256)] gas state substate .empty) _
  ggo []
  refine Triple.consequence (return_knownGA
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by exact List.mem_cons_self ..) (by rw [size_wordBytes]; decide)) (fun _ h => h) ?_
  rintro e ⟨hr, -, he, ho, -, hs, hu⟩
  refine ⟨hr, he, ?_, hs, hu⟩
  rw [ho, wordBytes_toNat]
  rfl

/-- The result of every successful call of `REVOKE_TYPEHASH()`. -/
theorem Proofs.revokeTypehash_sound (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = REVOKE_TYPEHASH_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    stopped.output = word REVOKE_TYPEHASH ∧ ReadsAs stopped.state state ∧
      stopped.substate.logs = substate.logs := by
  exact PureBody.sound (@typehashBody _ message) hfork hcode hvalue hprecompile
    hselector hrun herr

/-- The canonical call of `REVOKE_TYPEHASH()` runs with the counted gas. -/
theorem Proofs.revokeTypehash_runs (hfork : .shapella ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hdata : message.data = beBytes 4 REVOKE_TYPEHASH_SELECTOR)
    (hgas : TYPEHASH_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = word REVOKE_TYPEHASH ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  exact PureBody.runs (@typehashBody _ message) hfork hcode hvalue hprecompile hdata
    (by decide) (by decide) (Nat.le_trans (by decide) hgas)

end AuthorizationRevocationRegistry
