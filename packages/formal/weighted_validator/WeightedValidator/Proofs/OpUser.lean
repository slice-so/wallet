import WeightedValidator.Proofs.OpLoop
import WeightedValidator.Proofs.OpParse
import WeightedValidator.Proofs.OpVerify

namespace WeightedValidator

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- At the direct call to _verifyUserOp, a true return requires opApprovals for the
installed configuration. False is allowed even for a valid set of approvals. -/
theorem opVerifyUserOp {imm : Immutables} {fork : Fork} {message : Message fork}
    {state initial : TransactionState} {substate : Substate} {op : PackedUserOperation}
    {hash base size bound : Nat} {tail : List U256} {final proposal : U256}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hf : .shapella ≤ fork) (ready : PrecompileReady message initial (toAddressMasked 1))
    (hd : message.data = opCalldata op hash) (hs : message.data.size < 2 ^ 61)
    (lo : 128 ≤ base) (hb : base ≤ 736) (hu : size ≤ 2 ^ 62)
    (ht : tail.length ≤ 15) (reads : ReadsAs state initial) :
    let cfg := installed initial message.currentTarget message.caller
    (∀ st ss output frame q t (ok : Bool), ReadsAs st initial → 128 ≤ q → q < 2 ^ 80 →
      (ok = true → opApprovals (verifierAnswers message initial) cfg proposal.toNat final.toNat
        op.signature) →
      KnownAny (codeWith imm) message 0x1c2e (w (if ok then 1 else 0) :: tail) t
        [(64, wordBytes (w q))] st ss output frame → Safe bound (processRunner fork bound) Q frame) →
    KnownAny (codeWith imm) message 0x256e
      (w cfg.threshold :: w op.signature.size :: w (100 + opSignatureOffset op) :: final ::
        proposal :: message.caller.toU256 :: 0 :: w 0x1c2e :: tail)
      size [(64, wordBytes (w base))] state substate .empty e →
    Safe bound (processRunner fork bound) Q e := by
  intro cfg finish entry
  by_cases zero : w cfg.threshold = 0
  · rw [zero] at entry
    exact Safe.of_any (opZeroThreshold hf (by omega) (by validator_dest))
      (fun frame => finish state substate .empty frame base size false reads lo (by omega)
        (by simp)) entry
  have positive : 0 < cfg.threshold := Nat.pos_of_ne_zero fun h => zero (by rw [h]; rfl)
  refine Safe.of_any (opParseEntry hf (by omega) zero) ?_ entry
  intro before parser
  refine Safe.of_any (opParseToLoop hf ht lo hb hd hs (by validator_dest)) ?_ parser
  rintro frame (empty | ⟨xs, ends, n, facts, parsed, count, hc, he, hm, loop⟩)
  · exact finish state substate .empty frame (base + 32) _ false reads (by omega) (by omega)
      (by simp) empty
  have loc := opSignature op hash (hd ▸ hs)
  rw [← hd] at loc
  obtain ⟨-, -, fit, eq⟩ := loc
  have sliceAt := signatureAtSlice hs fit eq
  have hl : op.signature.size < 2 ^ 61 := by omega
  obtain ⟨-, upper, -⟩ := opArrayBounds parsed count hl hb
  let ptr := base + 32 + 32 * ends.length
  let free := ptr + 32 + 32 * n
  refine opLoop (proposal := proposal) (final := final) hf ready sliceAt hl parsed count lo hb ht
    ends.length [] 0 0 free _ ((ptr, wordBytes (w n)) :: facts) (by simp) (by simp) reads
    (Nat.le_refl _) (le_memSize' ..) ?_ (List.mem_cons_of_mem _ hc)
    (fun j h => List.mem_cons_of_mem _ (he j h)) List.mem_cons_self (by simp) ?_ ?_ loop
  · unfold free ptr
    refine memSize_le (memSize_le (memSize_le (memSize_le ?_ ?_) ?_) ?_) ?_ <;> simp <;> omega
  · simp only [List.forall_mem_cons, List.length_nil]
    refine ⟨?_, fun x hx => by have := hm x hx; omega⟩
    simp [ptr, size_wordBytes]; omega
  · intro st ss output after q t ok unchanged low high checked result
    exact finish st ss output after q t ok unchanged low high
      (fun yes => opApprovals_of_checked positive parsed.spec.1 (checked yes)) result

end WeightedValidator
