import BytecodeLogic.ReturnWord
import CompositeKeyVerifier.Proofs.Loop
import BytecodeLogic.Writes

/-!
# Writes inside memory of any size

The check of a 20-byte member writes the input of ECRECOVER at `0x00`-`0x80`, inside memory of
any size from 128 bytes. `mstore_inGA` and `calldatacopy_inGA` (`BytecodeLogic/Writes.lean`) are
the rules of those writes when the size of memory is not a numeral and the range lies inside it;
`rgo` is `ggow` with them first.
`return_refusal_at` is the RETURN of the word of refusal written at the free memory pointer.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

/-- A write of a numeral range inside memory, whose size the hypotheses bound. -/
macro "rmstep" : tactic => `(tactic| ((first
  | (refine' Triple.seq (mstore_inGA ?lt ?op ?inside ?gas) ?next
     case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
     case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
     case inside => simp only [BitVec.reduceToNat]; omega
     case gas => evm_gas)
  | (refine' Triple.seq (calldatacopy_inGA ?lt ?op ?nz ?inside ?gas) ?next
     case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
     case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
     case nz => evm_decide
     case inside => simp only [BitVec.reduceToNat]; omega
     case gas => evm_memGas))
  <;> evm_tidyK))

/-- `ggow` with writes inside memory taken first. -/
macro "rgo" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | rmstep | gwstep | gstep | (cnorm [$ls,*]; first | rmstep | gwstep | gstep)))

/-- `rgo` until the program counter is `n`. -/
macro "rgountil " n:num " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | rmstep | gwstep | gstep |
    (cnorm [$ls,*]; first | rmstep | gwstep | gstep)))

end CompositeKeyVerifier

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The RETURN of the word of refusal that `verify` wrote at the free memory pointer `p`. -/
theorem return_refusal_at {gas p size : Nat} {facts : List (Nat × ByteArray)} (hp : p < 2 ^ 254) :
    HoareGA fork (Known CODE message 116 [w p, sub (add (32#256) (w p)) (w p), w 38458136] size
        ((p, wordBytes
          115792089210356248756420345214020892766250353992003419616917011526809519390720#256) ::
          facts) gas state substate rd)
      (Returned state substate false) := by
  rw [sub_add_32 p]
  refine Triple.consequence (return_knownGA (start := w p) (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self) (by rw [size_wordBytes, w_toNat (by decide)])) (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

end CompositeKeyVerifier.Recover
