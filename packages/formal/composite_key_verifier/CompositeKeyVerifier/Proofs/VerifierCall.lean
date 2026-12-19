import CompositeKeyVerifier.Proofs.Low
import CompositeKeyVerifier.Assumptions
import BytecodeLogic.VerifierCall

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}

abbrev AfterCall := @VerifierAfter fork CODE 1786

/-! ## The rule of the call -/

/-- The STATICCALL at `0x6f9`, with any gas: from the frame that holds the call's operands, with
the call data `D` in memory at `p + 32` and the facts of memory from 32 on, every run that ends
with no error goes through a frame of `AfterCall`. -/
theorem staticcall_safe (hfork : .shapella ≤ fork) (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {message : Message fork} {start : TransactionState}
    {v p len size G : Nat} {D : ByteArray} {ask : U256} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} {evm : Evm fork Nat}
    (hsize : size < 2 ^ 64) (hp : p + 32 + len ≤ size) (h32 : 32 ≤ size)
    (hfact : (p + 32, D) ∈ facts) (hD : D.size = len) (hfar : ∀ f ∈ facts, 32 ≤ f.1)
    (hreads : ReadsAs state start)
    (hpost : ∀ evm, AfterCall message start v D rest size facts evm → Safe bound runChild Q evm)
    (hk : Known CODE message 1785 (ask :: w v :: w (p + 32) :: w len :: 0 :: 32#256 :: rest)
      size facts G state substate rd evm) :
    Safe bound runChild Q evm := by
  exact verifierStaticcall (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hfork meets (by omega) hp h32 hfact hD hfar hreads hpost hk

end CompositeKeyVerifier
