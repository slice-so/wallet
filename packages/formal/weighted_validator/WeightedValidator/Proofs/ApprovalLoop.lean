import WeightedValidator.Proofs.ApprovalWeight
import WeightedValidator.Proofs.Approvals
import BytecodeLogic.Top

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state start : TransactionState}
  {substate : Substate} {sig rd : ByteArray} {sender hash bound : Nat}
  {xs : List Approval} {ends : List Nat} {facts : List (Nat × ByteArray)}
  {Q : Evm fork Nat → Prop} {e : Evm fork Nat}

/-- A recorded read does not change the owner's weight in _verifySorted. -/
private theorem sameWeight (reads : ReadsAs state start) (id : Nat) :
    (installed state message.currentTarget message.caller).weight id =
      (installed start message.currentTarget message.caller).weight id := by
  simp only [installed, (reads.1 message.currentTarget (by simp)).2.1]

/-- Each continuation of _verifySorted spends at least one unit of the threshold.
This bounds the growth of the free pointer across all verifier calls. -/
theorem approvalLoop (hf : .shapella ≤ fork)
    (ready : PrecompileReady message start (toAddressMasked 1))
    (hd : message.data = messageCalldata sender hash sig) (hl : sig.size < 2 ^ 61)
    (parsed : Ends sig 0 xs ends)
    (hc : (384, wordBytes (w ends.length)) ∈ facts)
    (he : ∀ j (hj : j < ends.length), (416 + 32 * j, wordBytes (w ends[j])) ∈ facts)
    (d : U256) (tail : List U256) (ht : tail.length ≤ 9)
    (fuel i total p size : Nat) (prev old : U256)
    (hi : i < ends.length) (left : i + fuel = ends.length)
    (hp : 128 ≤ p) (fit : p ≤ size) (small : size ≤ 2 ^ 62 + total * 2 ^ 18)
    (hm : ∀ x ∈ facts, 128 ≤ x.1 ∧ x.1 + x.2.size ≤ p)
    (reads : ReadsAs state start) :
    let cfg := installed start message.currentTarget message.caller
    total < cfg.threshold →
    (∀ st ss output frame q t (ok : Bool), ReadsAs st start → 128 ≤ q → q < 2 ^ 64 →
      (ok = true → Checked (verifierAnswers message start) d.toNat cfg
        (prev.toNat % 2 ^ 160) total (xs.drop i)) →
      KnownAny (codeWith imm) message 0x223b (w (if ok then 1 else 0) :: tail) t
        [(64, wordBytes (w q))] st ss output frame → Safe bound (processRunner fork bound) Q frame) →
    KnownAny (codeWith imm) message 0x29e4 (w i :: verifyLocals sig.size ends.length prev old (w total)
      (w cfg.threshold) d message.caller.toU256 (0x223b#256 :: tail))
      size ((64, wordBytes (w p)) :: facts) state substate rd e →
    Safe bound (processRunner fork bound) Q e := by
  induction fuel generalizing i total p size prev old state substate rd e with
  | zero => omega
  | succ fuel ih =>
    intro cfg below finish entry
    have hb : cfg.threshold < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
    have count : ends.length < 2 ^ 61 := by have := parsed.spec.2.2; omega
    have hr : PrecompileReady message state (toAddressMasked 1) :=
      ⟨ready.1, by rw [reads.1.getAccount_eq (by simp)]; exact ready.2⟩
    have ix : i < xs.length := by rw [parsed.spec.2.1]; exact hi
    have drop : xs.drop i = xs[i] :: xs.drop (i + 1) := (List.getElem_cons_drop ix).symm
    refine Safe.of_any (approvalCall hi count (by simp; omega) _ _ _ _ _ _ _) ?_ entry
    intro call stack
    by_cases more : i < ends.length - 1
    all_goals simp only [more, ite_true, ite_false] at stack
    all_goals
      refine approvalRecovered hf reads hr (messageSignatureAt hd) hl parsed hi (by decide) hc he hp (by omega) fit (by omega)
        hm (by simp [verifyLocals]; omega) (by validator_dest) ?_ stack
      intro st ss output frame value q t same answer grows inside large returned
      have low : 128 ≤ q := by omega
      have upper : q < 2 ^ 64 := by omega
      have keep : ∀ x ∈ (64, wordBytes (w q)) :: facts, 64 ≤ x.1 := by
        simp only [List.forall_mem_cons]
        exact ⟨by decide, fun x hx => by have := hm x hx; omega⟩
      have refuse : ∀ st' ss' frame', ReadsAs st' start →
          KnownAny (codeWith imm) message 0x223b (0 :: tail) t ((64, wordBytes (w q)) :: facts)
            st' ss' output frame' → Safe bound (processRunner fork bound) Q frame' := by
        rintro st' ss' frame' same' ⟨g, hk⟩
        exact finish st' ss' output frame' q t false same' low upper (by simp)
          ⟨g, hk.mono fun _ h => List.mem_cons.mpr (.inl (List.mem_singleton.mp h))⟩
    · refine Safe.of_any (approvalOrder hf (by omega) (some (w i))) ?_ returned
      intro ordered test
      split at test
      case isFalse => exact refuse _ _ _ same test
      rename_i order
      rcases answer with zero | ⟨id, valid⟩
      · subst value; simp at order
      refine Safe.of_any (priorWeight hf (by omega) keep (by omega) below hb) ?_ test
      rintro after ⟨st', ss', same', result⟩
      rw [sameWeight (message := message) same, id] at result
      split at result
      · exact refuse _ _ _ (same'.trans same) result
      rename_i good
      have pos := Nat.pos_of_ne_zero (not_or.mp good).1
      have next := Nat.lt_of_not_ge (not_or.mp good).2
      refine ih (i + 1) _ q t value value (by omega) (by omega) low inside
        (by omega) (fun x hx => by have := hm x hx; exact ⟨this.1, by omega⟩)
        (same'.trans same) next ?_ result
      intro s u out final r n ok unchanged lo up checked hk
      refine finish s u out final r n ok unchanged lo up ?_ hk
      intro yes
      rw [drop]
      rw [id] at order
      have rest := checked yes
      rw [id] at rest
      exact .more order pos valid next rest
    · refine Safe.of_any (approvalOrder hf (by omega) none) ?_ returned
      intro ordered test
      split at test
      case isFalse => exact refuse _ _ _ same test
      rename_i order
      rcases answer with zero | ⟨id, valid⟩
      · subst value; simp at order
      refine Safe.of_any (lastWeight hf (by omega) keep (by omega) below hb) ?_ test
      rintro after ⟨st', ss', same', result⟩
      rw [sameWeight (message := message) same, id] at result
      split at result
      · exact refuse _ _ _ (same'.trans same) result
      rename_i good
      obtain ⟨g, hk⟩ := result
      refine finish st' ss' output after q t true (same'.trans same) low upper ?_
        ⟨g, hk.mono fun _ h => List.mem_cons.mpr (.inl (List.mem_singleton.mp h))⟩
      intro _
      rw [drop, List.drop_eq_nil_of_le (by rw [parsed.spec.2.1]; omega)]
      rw [id] at order
      exact .last order (Nat.pos_of_ne_zero (not_or.mp good).1) valid below
        (Nat.le_of_not_lt (not_or.mp good).2)

end WeightedValidator
