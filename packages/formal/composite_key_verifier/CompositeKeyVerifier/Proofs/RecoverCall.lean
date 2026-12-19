import BytecodeLogic.RecoverCall
import CompositeKeyVerifier.Proofs.Low
import BytecodeLogic.Call
import BytecodeLogic.Frames
import BytecodeLogic.Precompile
import CompositeKeyVerifier.Proofs.RecoverBytes

/-!
# The call to ECRECOVER

`staticcall_one_safe`: from the STATICCALL to the precompile at address 1 (at `0x6af`), with the
128 bytes of input at the start of memory, every run that ends with no error ends as one of two
continuations says: with the precompile's 32 bytes of output at `0x40` and as return data, when
it returned some; with no fact of memory and no return data, when it returned none, had too little
gas, or the call was too deep. The states that the call leaves read as the caller's.
`gas_safe` is the GAS before it (at `0x6ae`).
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open GasCosts
open EthLib.Execution.State.TransactionState (SameOutside ReadsAs)
open BytecodeLogic

variable {fork : Fork}

theorem delegatedAddress_empty' : delegatedAddress .empty = none := by
  simp [delegatedAddress, isValidDelegation, DELEGATION_SIZE]

variable {bound : Nat} {runChild : MessageRunner fork Nat bound}

/-- The STATICCALL to ECRECOVER, from any gas. -/
theorem staticcall_one_safe (hfork : .shapella ≤ fork)
    (meets : Meets RunsPrecompile runChild)
    {message : Message fork} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {size : Nat} (hmem : 128 ≤ size) {G : U256} {rest : List U256}
    {g : Nat} {Q : Evm fork Nat → Prop}
    (h32 : (Precompiles.Ecrecover.compute input).size = 32 → ∀ g' state' substate' evm,
      ReadsAs state' state →
      Known CODE message 1712 (1 :: rest) size [(64, Precompiles.Ecrecover.compute input)] g'
        state' substate' (Precompiles.Ecrecover.compute input) evm → Safe bound runChild Q evm)
    (h0 : ∀ (flag : U256) g' state' substate' evm, ReadsAs state' state →
      Known CODE message 1712 (flag :: rest) size [] g' state' substate' .empty evm →
      Safe bound runChild Q evm)
    {evm : Evm fork Nat}
    (h : Known CODE message 1711 (G :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 :: rest) size
      facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  refine recoverCallSafe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hfork meets hpre hcode1 hin hsize hmem ?_ ?_ h
  · intro full g st ss e reads hk
    exact h32 full g st ss e reads (hk.mono (by simp))
  · intro flag g st ss e reads hk
    exact h0 flag g st ss e reads (hk.mono (by simp))

/-- GAS, from any gas: it pushes some word, or the frame stops with an error. -/
theorem gas_safe {message : Message fork} {stack : List U256} {facts : List (Nat × ByteArray)}
    {g : Nat} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {Q : Evm fork Nat → Prop} (hstack : stack.length < STACK_LIMIT)
    {size : Nat} (hnext : ∀ (G : U256) g' evm, Known CODE message 1711 (G :: stack) size facts g'
      state substate rd evm → Safe bound runChild Q evm)
    {evm : Evm fork Nat} (h : Known CODE message 1710 stack size facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  exact BytecodeLogic.gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hstack hnext h

end CompositeKeyVerifier.Recover
