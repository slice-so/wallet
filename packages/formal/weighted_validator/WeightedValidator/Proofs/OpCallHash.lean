import WeightedValidator.Proofs.OpCalls
import WeightedValidator.Proofs.Body
import BytecodeLogic.Layout

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

-- The copy, clearing store and hash use two memory expansions at a variable length.
set_option maxHeartbeats 600000 in
/-- validateUserOp hashes just the callData bytes, excluding the word cleared after them. -/
theorem proposalCallHash {imm : Immutables} {fork : Fork} {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {op : PackedUserOperation}
    {hash size p : Nat} {tail : List U256}
    (hf : .shapella ≤ fork) (hd : message.data = opCalldata op hash)
    (hs : message.data.size < 2 ^ 61) (hp : 128 ≤ p) (hi : p ≤ size)
    (hb : p < 2 ^ 64) (ht : tail.length ≤ 40) :
    let offset := 288 + (encodeBytes op.initCode).size
    let n := op.callData.size
    Hoare fork (KnownAny (codeWith imm) message 0x1acb
      (w n :: w (100 + offset) :: tail) size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x1ae3
        (keccak op.callData :: w p :: tail) (memSize (memSize size (p + n)) (p + n + 32))
        [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  intro offset n
  have hh := opCalls op hash (hd ▸ hs)
  rw [← hd] at hh
  obtain ⟨-, -, fit, eq⟩ := hh
  change 100 + offset + n ≤ message.data.size at fit
  refine any_of (cost := 250 + 3 * wordCount n + growth size (p + n) +
    growth (memSize size (p + n)) (p + n + 32) + keccak256Cost (w n))
    (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  validator_until 6862
  refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
    (List.mem_cons_self ..) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 14822
  refine Triple.seq (append_calldataGA (bytes := op.callData) (by omega) (by omega)
    (by change n < 2 ^ 255; omega) hi (by simp [size_wordBytes]; omega) fit eq
    (by validator_code) (by validator_code) (by change 3 + 3 * wordCount n + growth size (p + n) ≤ _; omega)) ?_
  simp only [Nat.reduceAdd, ← show n = op.callData.size from rfl]
  generalize he : g - 40 - (3 + 3 * wordCount n + growth size (p + n)) = remaining
  have gas : 180 + growth (memSize size (p + n)) (p + n + 32) + keccak256Cost (w n) ≤ remaining := by omega
  validator_until 14828
  cnorm [Nat.add_comm n p]
  refine Triple.seq (mstore_wGA (by omega) (by validator_code) (by validator_code) (by omega)) ?_
  rw [keep_all_apart (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact .inl (by simp [n])
    · obtain rfl := List.mem_singleton.mp old
      exact .inl (by simp [size_wordBytes]; omega))]
  simp only [Nat.reduceAdd]
  generalize he2 : remaining - 14 - (3 + growth (memSize size (p + n)) (p + n + 32)) = last
  have lastGas : 120 + keccak256Cost (w n) ≤ last := by omega
  validator_until 6876
  refine Triple.seq (mload_knownGA (word := w p) (by validator_code) (by validator_code)
    (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_self ..))) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 6882
  cnorm [Nat.add_sub_cancel_left]
  refine Triple.seq (keccak256_knownGA (bytes := op.callData) (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; exact List.mem_cons_of_mem _ (List.mem_cons_self ..))
    (by rw [w_toNat (by omega)]) (by omega)) ?_
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq =>
    List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq)⟩

end WeightedValidator
