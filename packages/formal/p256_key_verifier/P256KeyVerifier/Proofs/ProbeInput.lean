import P256KeyVerifier.Proofs.SignatureInput

/-!
# The probe input

The probe writes the five test words and asks for the result over the first word.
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


def probeHash : Nat := 0x532eaabd9574880dbf76b9b8cc00832c20a6ec113d682299550d7a6e0f345e25
def probeX : Nat := 0x4a03ef9f92eb268cafa601072489a56380fa0dc43171d7712813b3a19a1eb5e5
def probeY : Nat := 0x3e213e28a608ce9a2f4a17fd830c6654018a79b3e0263d91a8ba90622df6f2f0
def probeVector := p256Input probeHash 5 1 probeX probeY

/- The five stores expand memory in stages, charging the difference at each step. -/
set_option maxHeartbeats 3000000 in
/-- The probe writes its vector at the free memory pointer. -/
theorem probeWrites (hfork : .fusaka ≤ fork)
    (hm : 128 ≤ m) (hm' : m + 160 < 2 ^ 32) (hf : Below m facts)
    (hstack : rest.length ≤ 1016) (hmod : size % 32 = 0)
    (hg : 95 + growth size (m + 160) ≤ g) :
    HoareGA fork (Known CODE message 0x95f (1647#256 :: rest) size facts g state substate rd)
      (Known CODE message 0xdc3
        (w m :: 0 :: 2408#256 :: 0 :: 1647#256 :: rest) (memSize size (m + 160))
        ((m, probeVector) :: facts) (g - 95 - growth size (m + 160)) state substate rd) := by
  have cost := writesCost hmod m
  iterate 8 gstep
  refine Triple.seq (mload_knownGA (word := w m)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hf.1 (by omega)) ?_
  iterate 2 gstep
  input_store
  iterate 4
    iterate 4 gstep
    cnorm []
    input_store
  simp (disch := decide) only [wordBytes_w]
  apply Triple.of_imp
  intro e hk
  exact changeGas (joinInput (h := probeHash) (r := 5) (s := 1) (x := probeX)
    (y := probeY) hk) (by omega)

/-- The probe prepares a STATICCALL at the free memory pointer. -/
theorem probeInput (hfork : .fusaka ≤ fork)
    (hm : 128 ≤ m) (hm' : m + 160 < 2 ^ 32) (hf : Below m facts)
    (hstack : rest.length ≤ 1013) (hmod : size % 32 = 0)
    (hg : 110 + growth size (m + 160) ≤ g) :
    HoareGA fork (Known CODE message 0x95f (1647#256 :: rest) size facts g state substate rd)
      (Known CODE message 0xdcc
        (256#256 :: w m :: 160#256 :: w m :: 32#256 :: w m :: 0 :: 2408#256 :: 0 ::
          1647#256 :: rest) (memSize size (m + 160)) ((m, probeVector) :: facts)
        (g - 110 - growth size (m + 160)) state substate rd) := by
  refine Triple.seq (probeWrites hfork hm hm' hf (by omega) hmod (by omega)) ?_
  iterate 5 gstep
  apply Triple.of_imp
  intro e hk
  exact changeGas hk (by omega)

end P256KeyVerifier
