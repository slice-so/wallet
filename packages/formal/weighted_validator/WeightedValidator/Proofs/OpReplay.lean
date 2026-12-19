import WeightedValidator.Proofs.Operation

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {tail : List U256}
  {x : U256}

-- The name and version allocations and both nested hashes normalize together.
set_option maxHeartbeats 1500000 in
theorem replayHash (hf : .shapella ≤ fork) (ht : tail.length ≤ 40) :
    Hoare fork (KnownAny (codeWith imm) message 0x245b (1 :: x :: 0x1a8c#256 :: tail)
      256 [(64, wordBytes 256#256)] state substate .empty)
      (fun e => (KnownAny (codeWith imm) message 0x1a8c
        (w (hashForMode message.currentTarget.toU256.toNat message.blockEnv.chainId.toNat true x.toNat) :: tail)
        384 [(64, wordBytes 384#256)] state substate .empty e) ∨ Failed e) := by
  refine any_of (cost := 600) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 6796
  refine Triple.of_imp fun e he => ?_
  have hn : memoryReadBytes (wordBytes
      0x576569676874656456616c696461746f72000000000000000000000000000000#256) 0 17 =
      "WeightedValidator".toUTF8 := by decide
  have hv : memoryReadBytes (wordBytes
      0x302e302e31000000000000000000000000000000000000000000000000000000#256) 0 5 =
      "0.0.1".toUTF8 := by decide
  rw [hn, hv, show memoryReadBytes (wordBytes 6401#256) 30 2 = beBytes 2 0x1901 by decide] at he
  simp only [wordBytes_toNat] at he
  simp only [hashForMode, ite_true, ByteArray.append_assoc, w, BitVec.ofNat_toNat]
  refine ⟨_, he.mono ?_⟩
  intro fact hf
  obtain rfl := List.mem_singleton.mp hf
  exact List.mem_cons_of_mem _ (List.mem_cons_self ..)

end WeightedValidator
