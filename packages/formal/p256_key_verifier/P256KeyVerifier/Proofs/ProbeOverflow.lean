import P256KeyVerifier.Proofs.ProbeInput
import P256KeyVerifier.Proofs.SignatureOverflow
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

/- The proof follows each new maximum of the stack up to the GAS instruction. -/
set_option maxHeartbeats 3000000 in
/-- A probe with no space for the six call operands cannot succeed. -/
theorem probeOverflow (hfork : .fusaka ≤ fork)
    (hm : 128 ≤ m) (hm' : m + 160 < 2 ^ 32) (hf : Below m facts)
    (hstack : ¬rest.length ≤ 1013)
    (hk : Known CODE message 0x95f (1647#256 :: rest) size facts g state substate rd evm) :
    Safe bound runner Q evm := by
  have hmod := hk.2.2.1
  have cost := writesCost hmod m
  refine Safe.of_fault_prefix (extra := 110 + growth size (m + 160)) hk ?_
  by_cases room : rest.length ≤ 1016
  case neg =>
    gstep
    push_room 1022 for rest
    push_room 1021 for rest
    push_room 1020 for rest
    iterate 3 gstep
    push_room 1019 for rest
    refine Triple.seq (mload_knownGA (word := w m)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      hf.1 (by omega)) ?_
    push_room 1018 for rest
    push_room 1017 for rest
    input_store
    iterate 2 gstep
    overflow_end
  refine Triple.seq (probeWrites hfork hm hm' hf room hmod (by omega)) ?_
  iterate 3 gstep
  push_room 1015 for rest
  push_room 1014 for rest
  overflow_end

end P256KeyVerifier
