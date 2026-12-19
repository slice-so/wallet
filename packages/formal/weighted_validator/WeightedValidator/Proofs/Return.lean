import WeightedValidator.Proofs.Result
import BytecodeLogic.ReturnWord

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The RETURN at `0x11a` of the word that the code wrote at `p`. -/
theorem return_word {p size g : Nat} {X : U256} (hp : p < 2 ^ 64) :
    HoareGA fork (Known CODE message 0x11a [w p, sub (add (32#256) (w p)) (w p), w 0xf551e2ee] size
        [(p, wordBytes X), (64, wordBytes (w p))] g state substate rd)
      (fun evm => evm.running = false ∧ evm.error = none ∧ evm.output = wordBytes X ∧
        evm.state = state ∧ evm.substate = substate) := by
  rw [sub_add_32 p]
  refine Triple.consequence (return_knownGA (out := wordBytes X)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
    (by rw [size_wordBytes, w_toNat (by decide)]))
    (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  exact ⟨h1, h2, h3, h5, h6⟩

macro "validator_store" : tactic => `(tactic| (
  refine' Triple.seq (mstore_wGA ?hp ?lt ?op ?gas) ?next
  case hp => omega
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case gas => omega
  simp (disch := omega) only [keep_cons_before, keep_cons_after, keep_nil']))

private theorem maskResult (ok : Bool) :
    bitwiseAnd (w ((if ok then 0x1626ba7e else 0xffffffff) * 2 ^ 224))
      (w (0xffffffff * 2 ^ 224)) = w ((if ok then 0x1626ba7e else 0xffffffff) * 2 ^ 224) := by
  cases ok <;> decide

private theorem encoded (ok : Bool) :
    wordBytes (bitwiseAnd (w ((if ok then 0x1626ba7e else 0xffffffff) * 2 ^ 224))
      (w (0xffffffff * 2 ^ 224))) = messageWord ok := by
  rw [maskResult, wordBytes_w (by cases ok <;> decide)]
  rfl

-- The two result words each need the memory expansion and the return sequence normalized.
set_option maxHeartbeats 1500000 in
theorem encodeResult {p size g : Nat} (ok : Bool) (hp : 128 ≤ p) (hp' : p < 2 ^ 64)
    (hg : 200 + growth size (p + 32) ≤ g) :
    HoareGA fork (Known CODE message 0x435
        [w ((if ok then 0x1626ba7e else 0xffffffff) * 2 ^ 224), w 0xf551e2ee]
        size [(64, wordBytes (w p))] g state substate rd)
      (fun evm => evm.running = false ∧ evm.error = none ∧ evm.output = messageWord ok ∧
        evm.state = state ∧ evm.substate = substate) := by
  cases ok <;> simp only [Bool.false_eq_true, ite_false, ite_true, Nat.reducePow, Nat.reduceMul] <;>
    (repeat (first | validator_store | validator_step)) <;>
    refine Triple.consequence (return_word hp') (fun _ h => h) ?_ <;>
    rintro evm ⟨h1, h2, h3, h4, h5⟩ <;> refine ⟨h1, h2, ?_, h4, h5⟩ <;>
    rw [h3]
  · exact encoded false
  · exact encoded true

end WeightedValidator
