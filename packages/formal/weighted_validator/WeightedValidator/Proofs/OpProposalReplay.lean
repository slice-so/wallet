import WeightedValidator.Proofs.OpStruct

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {tail : List U256}
  {x : U256}

macro "proposal_in" : tactic => `(tactic| (
  refine' Triple.seq (mstore_inGA ?lt ?op ?inside ?gas) ?next
  case lt => validator_code
  case op => validator_code
  case inside => simp only [BitVec.reduceToNat, Nat.reduceAdd]; omega
  case gas => omega
  evm_tidyK))

macro "proposal_grow " n:num : tactic => `(tactic| (
  refine mstore_bGA (p := $n) (B := 2 ^ 62) (by decide) (by validator_code) (by validator_code)
    (by omega) (by decide) (by decide) (by omega) ?_
  rintro _ _ ⟨_, _, _, _, _, _, _, _⟩
  evm_tidyK))

macro "proposal_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | validator_step | proposal_in))

-- The name and version allocations and both nested hashes normalize together.
set_option maxHeartbeats 1500000 in
theorem proposalReplay {sz : Nat} (hs : 608 ≤ sz) (hu : sz ≤ 2 ^ 62) (hf : .shapella ≤ fork) (ht : tail.length ≤ 40) :
    Hoare fork (KnownAny (codeWith imm) message 0x245b (1 :: x :: 0x1b54#256 :: tail)
      sz [(64, wordBytes 608#256)] state substate .empty)
      (fun e => (∃ size, 736 ≤ size ∧ size ≤ 2 ^ 62 ∧ KnownAny (codeWith imm) message 0x1b54
        (w (hashForMode message.currentTarget.toU256.toNat message.blockEnv.chainId.toNat true x.toNat) :: tail)
        size [(64, wordBytes 736#256)] state substate .empty e) ∨ Failed e) := by
  refine any_of (cost := 800 + memoryGasCost (2 ^ 62)) (by
    rintro k e ⟨size, hl, hh, h⟩
    exact ⟨size, hl, hh, KnownAny.of_addGas h⟩) ?_
  intro gas hg
  proposal_until 10471
  proposal_grow 608
  proposal_until 10513
  proposal_grow 640
  proposal_until 10525
  proposal_grow 672
  proposal_until 10562
  proposal_grow 704
  proposal_until 6996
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
  refine ⟨_, by omega, by omega, _, he.mono ?_⟩
  intro fact hf
  obtain rfl := List.mem_singleton.mp hf
  exact List.mem_cons_of_mem _ (List.mem_cons_self ..)

end WeightedValidator
