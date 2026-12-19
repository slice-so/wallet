import P256KeyVerifier.Proofs.SignatureInput
import BytecodeLogic.PrecompileCall

/-!
# Stack overflow before the precompile calls

If the stack lacks space, the first push beyond the limit stops the frame.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray} {m size g h r s x y : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}


variable {bound : Nat} {runner : MessageRunner fork Nat bound}
  {Q : Evm fork Nat → Prop} {evm : Evm fork Nat}

macro "overflow_end" : tactic => `(tactic| (
  apply Triple.of_imp
  intro high hk k low heq
  rw [heq] at hk
  exact Safe.of_fault (Known.of_addGas hk).2 (by evm_fault [CODE, CODE_NAT, CODE_SIZE])))

macro "push_room " n:num " for " tail:term : tactic => `(tactic| (
  by_cases room : List.length $tail ≤ $n
  case neg => overflow_end
  gstep))

/- The proof follows each new maximum of the stack up to the GAS instruction. -/
set_option maxHeartbeats 3000000 in
/-- A signature check with no space for the six call operands cannot succeed. -/
theorem signatureOverflow (hfork : .fusaka ≤ fork)
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hm : 128 ≤ m) (hm' : m + 160 < 2 ^ 32) (hf : Below m facts)
    (hstack : ¬rest.length ≤ 1010)
    (hk : Known CODE message 0x7a3
      (w y :: w x :: w s :: w r :: w h :: 827#256 :: rest) size facts g state substate rd evm) :
    Safe bound runner Q evm := by
  have hmod := hk.2.2.1
  have cost := writesCost hmod m
  refine Safe.of_fault_prefix (extra := 99 + growth size (m + 160)) hk ?_
  by_cases room : rest.length ≤ 1013
  case neg =>
    gstep
    push_room 1017 for rest
    push_room 1016 for rest
    refine Triple.seq (mload_knownGA (word := w m)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      hf.1 (by omega)) ?_
    push_room 1015 for rest
    push_room 1014 for rest
    input_store
    iterate 2 gstep
    overflow_end
  refine Triple.seq (signatureWrites hfork hh hr hs hx hy hm hm' hf room hmod
    (by omega)) ?_
  iterate 2 gstep
  have top := le_memSize' size (m + 160)
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by simp; omega) (by omega)) ?_
  simp (disch := omega) only [show BitVec.toNat (0 : U256) = 0 from rfl, keep_cons_hi,
    Below.keep_eq hm hf (.inr rfl)]
  iterate 3 gstep
  push_room 1012 for rest
  push_room 1011 for rest
  overflow_end

end P256KeyVerifier
