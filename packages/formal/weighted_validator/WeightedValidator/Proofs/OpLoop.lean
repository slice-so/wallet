import WeightedValidator.Proofs.ApprovalRecovered
import WeightedValidator.Proofs.OpLoopEntry
import WeightedValidator.Proofs.OpPriorStep
import WeightedValidator.Proofs.OpLastStep
import BytecodeLogic.Top

namespace WeightedValidator

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- The signer prefix in memory grows by one masked identifier. -/
private theorem extendPrefix {ids : List Nat} {ptr id : Nat} {facts : List (Nat × ByteArray)}
    (entries : ∀ j (h : j < ids.length), ids[j] < 2 ^ 160 ∧
      (ptr + 32 + 32 * j, wordBytes (w ids[j])) ∈ facts) (width : id < 2 ^ 160) :
    ∀ j (h : j < (ids ++ [id]).length), (ids ++ [id])[j] < 2 ^ 160 ∧
      (ptr + 32 + 32 * j, wordBytes (w (ids ++ [id])[j])) ∈
        (ptr + 32 + 32 * ids.length, wordBytes (w id)) :: facts := by
  intro j hj
  by_cases lt : j < ids.length
  · rw [List.getElem_append_left lt]
    exact ⟨(entries j lt).1, List.mem_cons_of_mem _ (entries j lt).2⟩
  · have eq : j = ids.length := by simp at hj; omega
    subst j
    simp [width]

-- The two continuations carry the indexed parse, memory ranges and installed weight sum.
set_option maxHeartbeats 1200000 in
/-- Each continuing proposal check fills one slot. The final check uses all those slots
and the final digest. The parse bounds memory growth even after reaching threshold. -/
theorem opLoop {dest : U256} {imm : Immutables} {fork : Fork} {message : Message fork}
    {state initial : TransactionState} {substate : Substate} {sig rd : ByteArray}
    {xs : List Approval} {ends : List Nat} {base offset n bound : Nat}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat} {tail : List U256}
    {final proposal : U256}
    (hf : .shapella ≤ fork) (ready : PrecompileReady message initial (toAddressMasked 1))
    (hd : SignatureAt message.data sig offset) (hl : sig.size < 2 ^ 61)
    (parsed : Ends sig 0 xs ends) (count : ends.length = n + 1)
    (lo : 128 ≤ base) (hb : base ≤ 65536) (ht : tail.length ≤ 22)
    (jump : isValidJumpDest (validJumpDestinations (codeWith imm)) dest.toNat = true)
    (fuel : Nat) (ids : List Nat) (prev old : U256) (free size : Nat)
    (facts : List (Nat × ByteArray)) (left : ids.length + fuel = ends.length)
    (hi : ids.length ≤ n) (reads : ReadsAs state initial) :
    let ptr := base + 32 + 32 * ends.length
    let cfg := installed initial message.currentTarget message.caller
    let total := (ids.map cfg.weight).sum
    ptr + 32 + 32 * n ≤ free → free ≤ size → size ≤ 2 ^ 64 + ids.length * 2 ^ 18 →
    (base, wordBytes (w ends.length)) ∈ facts →
    (∀ j (h : j < ends.length), (base + 32 + 32 * j, wordBytes (w ends[j])) ∈ facts) →
    (ptr, wordBytes (w n)) ∈ facts →
    (∀ j (h : j < ids.length), ids[j] < 2 ^ 160 ∧
      (ptr + 32 + 32 * j, wordBytes (w ids[j])) ∈ facts) →
    (∀ x ∈ facts, 128 ≤ x.1 ∧ x.1 + x.2.size ≤ ptr + 32 + 32 * ids.length) →
    (∀ st ss output frame q t (ok : Bool), ReadsAs st initial → 128 ≤ q → q < 2 ^ 80 →
      (ok = true → OpChecked (verifierAnswers message initial) cfg proposal.toNat final.toNat
        ids (prev.toNat % 2 ^ 160) total (xs.drop ids.length)) →
      KnownAny (codeWith imm) message dest.toNat (w (if ok then 1 else 0) :: tail) t
        [(64, wordBytes (w q))] st ss output frame → Safe bound (processRunner fork bound) Q frame) →
    KnownAny (codeWith imm) message 0x25f7
      (w ids.length :: opLastStack (w ptr) prev old (w total) (w base) (w cfg.threshold)
        (w sig.size) (w offset) final proposal message.caller.toU256 (dest :: tail))
      size ((64, wordBytes (w free)) :: facts) state substate rd e →
    Safe bound (processRunner fork bound) Q e := by
  induction fuel generalizing ids prev old free size facts state substate rd e with
  | zero => omega
  | succ fuel ih =>
    intro ptr cfg total alloc fit small hc he header entries hm finish entry
    obtain ⟨hn, upper, -⟩ := opArrayBounds parsed count hl hb
    have low : 128 ≤ ptr := by unfold ptr; omega
    have high : ptr < 2 ^ 64 := by unfold ptr; omega
    have hr : PrecompileReady message state (toAddressMasked 1) :=
      ⟨ready.1, by rw [reads.1.getAccount_eq (by simp)]; exact ready.2⟩
    have ix : ids.length < xs.length := by rw [parsed.spec.2.1]; omega
    have drop := (List.getElem_cons_drop ix).symm
    have head := List.mem_cons_of_mem (64, wordBytes (w free)) hc
    rw [count] at head
    unfold opLastStack at entry
    refine Safe.of_any (opLoopGuard (by simp; omega) (by omega) hn hi head) ?_ entry
    intro branch test
    by_cases more : ids.length < n
    case' pos =>
      rw [ite_eq_left more] at test
      refine Safe.of_any (opPriorCall (by simp; omega)) ?_ test
    case' neg =>
      have eq : ids.length = n := by omega
      rw [ite_eq_right more, eq] at test
      refine Safe.of_any (opLastCall (by simp; omega) (by omega) hn head) ?_ test
    all_goals
      intro call stack
      try rw [← eq] at stack
      refine approvalRecovered (i := ids.length) hf reads hr hd hl parsed (by omega) (by omega)
        hc he (by omega) (by omega) fit (by omega)
        (fun x hx => by have := hm x hx; omega) (by simp; omega) (by validator_dest) ?_ stack
      intro st ss output frame value q t same answer grows inside large returned
      have keep : ∀ x ∈ (64, wordBytes (w q)) :: facts, 64 ≤ x.1 := by
        simp only [List.forall_mem_cons]
        exact ⟨by decide, fun x hx => by have := hm x hx; omega⟩
    case pos =>
      refine Safe.of_any (opPriorStep (size := t) (free := q) hf (by omega) low high hn more (by omega)
        (opWeightSum (initial := initial) message ids) (by omega) (by omega)
        List.mem_cons_self (List.mem_cons_of_mem _ header) ?_) ?_ returned
      · intro x hx
        refine ⟨keep x hx, .inl ?_⟩
        rcases List.mem_cons.mp hx with rfl | oldFact
        · simp [size_wordBytes]; omega
        · exact (hm x oldFact).2
      rintro after ⟨st', ss', same', order, positive, gas, known⟩
      rcases answer with rfl | ⟨id, verified⟩
      · simp at order
      have weight : (installed st message.currentTarget message.caller).weight =
          cfg.weight := by simp only [cfg, installed, (same.1 message.currentTarget (by simp)).2.1]
      rw [weight] at positive known
      let v := value.toNat % 2 ^ 160
      let slot := (ptr + 32 + 32 * ids.length, wordBytes (w v))
      refine ih (rd := output) (substate := ss') (ids ++ [v]) value value q t (slot :: facts) (by simp; omega) (by simp; omega)
        (same'.trans same) (by omega) inside (by simp; omega) (List.mem_cons_of_mem _ hc)
        (fun j h => List.mem_cons_of_mem _ (he j h)) (List.mem_cons_of_mem _ header)
        (extendPrefix entries (Nat.mod_lt _ (Nat.two_pow_pos 160))) ?_ ?_ ?_
      · simp only [List.forall_mem_cons, List.length_append, List.length_singleton]
        refine ⟨?_, fun x hx => by have := hm x hx; omega⟩
        simp [slot, size_wordBytes]; omega
      · intro s u out last r z ok unchanged lower higher checked result
        refine finish s u out last r z ok unchanged lower higher ?_ result
        intro yes
        have rest := checked yes
        simp only [List.map_append, List.map_singleton, List.sum_append, List.sum_singleton,
          List.length_append, List.length_singleton, v, id] at rest
        rw [drop]
        rw [id] at order positive
        exact .more order positive verified rest
      · simp only [List.map_append, List.map_singleton, List.sum_append, List.sum_singleton,
          List.length_append, List.length_singleton]
        refine ⟨gas, known.mono ?_⟩
        simp only [List.forall_mem_cons, slot, v]
        exact ⟨by simp, by simp, fun _ h => by simp [h]⟩
    case neg =>
      rw [← eq] at header
      refine Safe.of_any (opLastStep (size := t) (ids := ids) hf (by omega) jump (by omega) keep same parsed (by omega) hl hb answer
        (List.mem_cons_of_mem _ header)
        (fun j h => ⟨(entries j h).1, List.mem_cons_of_mem _ (entries j h).2⟩)) ?_ returned
      rintro after ⟨st', ss', ok, unchanged, checked, gas, known⟩
      refine finish st' ss' output after q t ok unchanged (by omega) (by omega) ?_
        ⟨gas, known.mono (by simp)⟩
      rw [drop, List.drop_eq_nil_of_le (by rw [parsed.spec.2.1]; omega)]
      exact checked

end WeightedValidator
