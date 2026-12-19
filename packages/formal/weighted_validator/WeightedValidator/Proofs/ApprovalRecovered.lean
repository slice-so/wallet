import WeightedValidator.Proofs.KeyApproval
import WeightedValidator.Proofs.ApprovalSlice
import WeightedValidator.Proofs.WalletSigner

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- At any call site of _approval, a nonzero address returned for the
indexed approval is its confirmed signer. The end offsets remain in memory. -/
theorem approvalRecovered {fork : Fork} {message : Message fork}
    {state start : State.TransactionState} {substate : Substate} {rd sig : ByteArray}
    {xs : List Approval} {ends : List Nat} {facts : List (Nat × ByteArray)}
    {p size i base offset bound : Nat} {tail : List U256} {digest ret : U256}
    (hf : .shapella ≤ fork) (reads : ReadsAs state start)
    (ready : PrecompileReady message state (toAddressMasked 1))
    (hd : SignatureAt message.data sig offset) (hl : sig.size < 2 ^ 61)
    (parsed : Ends sig 0 xs ends) (hi : i < ends.length)
    (hbase : base < 2 ^ 64) (hc : (base, wordBytes (w ends.length)) ∈ facts)
    (he : ∀ j (hj : j < ends.length), (base + 32 + 32 * j, wordBytes (w ends[j])) ∈ facts)
    (hp : 128 ≤ p) (hb : p + 2 ^ 18 < 2 ^ 80) (fit : p ≤ size) (hs : size < 2 ^ 80)
    (hm : ∀ x ∈ facts, 128 ≤ x.1 ∧ x.1 + x.2.size ≤ p)
    (ht : tail.length ≤ 35) (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true)
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat} :
    let a := xs[i]'(by rw [parsed.spec.2.1]; exact hi)
    (∀ st ss output frame (value : U256) q t, ReadsAs st start →
      (value = 0 ∨ value.toNat % 2 ^ 160 = signerId digest.toNat a ∧
        confirmed (verifierAnswers message start) digest.toNat a) →
      p ≤ q → q ≤ t → t ≤ max size (p + 2 ^ 18) →
      KnownAny (codeWith imm) message ret.toNat (value :: tail) t ((64, wordBytes (w q)) :: facts)
        st ss output frame → Safe bound (processRunner fork bound) Q frame) →
    KnownAny (codeWith imm) message 0x2f25
      (approvalStack base offset i sig.size (digest :: message.caller.toU256 :: 0 :: ret :: tail))
      size ((64, wordBytes (w p)) :: facts) state substate rd e →
    Safe bound (processRunner fork bound) Q e := by
  intro a finish entry
  let pos := (0 :: ends)[i]'(by simp; omega)
  have count : ends.length < 2 ^ 61 := by have := parsed.spec.2.2; omega
  have prev : if i = 0 then pos = 0 else
      (base + 32 + 32 * (i - 1), wordBytes (w pos)) ∈ (64, wordBytes (w p)) :: facts := by
    unfold pos
    cases i with
    | zero => rfl
    | succ j => simpa using List.mem_cons_of_mem (64, wordBytes (w p)) (he j (by omega))
  obtain ⟨ha, le, width⟩ := parsed.lookup i hi
  change nextApproval sig pos = some (a, ends[i]) at ha
  have room : (digest :: message.caller.toU256 :: 0 :: ret :: tail).length ≤ 50 := by simp; omega
  have head := List.mem_cons_of_mem (64, wordBytes (w p)) hc
  refine Safe.of_any (approvalStart hf hbase hi count room head prev) ?_ entry
  intro mid sliceReady
  refine Safe.of_any (approvalEnd hf hbase hi count room head (List.mem_cons_of_mem _ (he i hi))
    le width hl) ?_ sliceReady
  intro before signer
  generalize a = item at ha finish
  cases item with
  | wallet signature =>
    refine walletSigner hf (meets_runsPrecompile bound) ready hd hl ha (by omega)
      (fun x hx => (hm x hx).1) ht hj ?_ signer
    intro st ss output frame value same answer returned
    refine finish st ss output frame value p size (same.trans reads) ?_
      (Nat.le_refl _) fit (Nat.le_max_left ..) returned
    rcases answer with rfl | zero
    · refine .inr ⟨?_, trivial⟩
      change (recovered digest.toNat signature % 2 ^ 256) % 2 ^ 160 = _
      exact Nat.mod_mod_of_dvd _ (by decide : 2 ^ 160 ∣ 2 ^ 256)
    · exact .inl zero
  | key owner signature =>
    refine keySigner hf (meets_runs fork bound) reads hd hl ha hp hb fit hs hm ht hj ?_ signer
    intro st ss output frame value q t same answer
    refine finish st ss output frame value q t same ?_
    exact answer.imp_right fun h => ⟨by rw [h.1]; rfl, h.2.2⟩

end WeightedValidator
