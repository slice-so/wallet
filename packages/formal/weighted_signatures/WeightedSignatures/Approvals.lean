import WeightedSignatures.Verifiers
import WeightedValidator.Proofs.KeyApproval

namespace WeightedSignatures

open EthLib.Base (Fork byteAtOrZero)
open EthLib.Execution.Evm (Message)
open EthLib.Execution.State (TransactionState)
open BytecodeLogic
open WeightedValidator

variable {fork : Fork} {top : Message fork} {start : TransactionState} {cfg : Configuration}
  {sig : ByteArray} {bound hash : Nat} {items : List Approval} {a : Approval}

/-- A complete parse fixes the signer list, hence also the split before its last item. -/
private theorem uniqueParse {pos : Nat} {other : List Approval}
    (p : Parsed sig pos items) (q : Parsed sig pos other) : items = other := by
  have stop : nextApproval sig sig.size = none := by
    simp [nextApproval, EthLib.Base.byteAtOrZero_of_size_le (Nat.le_refl sig.size)]
  induction p generalizing other with
  | done =>
    cases q with
    | done => rfl
    | more step _ => rw [stop] at step; cases step
  | more step _ ih =>
    cases q with
    | done => rw [stop] at step; cases step
    | more next rest =>
      cases Option.some.inj (step.symm.trans next)
      exact congrArg (_ :: ·) (ih rest)

/-- Every approval is the result of reading one item of the supplied signature. -/
private theorem parsedItem {pos : Nat} (parsed : Parsed sig pos items) (ha : a ∈ items) :
    ∃ i j, nextApproval sig i = some (a, j) := by
  induction parsed with
  | done => simp at ha
  | more next _ ih =>
    rcases List.mem_cons.mp ha with rfl | rest
    · exact ⟨_, _, next⟩
    · exact ih rest

private theorem signed (hf : .fusaka ≤ fork) (ready : Ready top start) (hh : bound < 2 ^ 256)
    (parsed : Parsed sig 0 items) (ha : a ∈ items) (positive : 0 < signerId bound a)
    (checked : 0 < cfg.weight (signerId bound a) ∧ confirmed (verifierAnswers top start) bound a) :
    Signed top start cfg bound a := by
  obtain ⟨i, j, item⟩ := parsedItem parsed ha
  refine ⟨positive, checked.1, ?_⟩
  cases a with
  | wallet signature =>
    refine ⟨?_, rfl⟩
    unfold nextApproval at item
    split at item
    · split at item
      · cases item
        rw [Recovery.size_slice (by omega)]
        omega
      · cases item
    · dsimp only at item
      split at item <;> cases item
    · cases item
  | key signer signature =>
    obtain ⟨-, hk, hs⟩ := keyLengths item
    exact keySigned hf ready hh hk hs
      (by simpa only [confirmed, verifierAnswers, decide_eq_true_eq] using checked.2)

/-- The leading zero in the strict order excludes zero recovery for every signer. -/
private theorem positive {xs : List Approval}
    (order : (0 :: xs.map (signerId bound)).Pairwise (· < ·)) (ha : a ∈ xs) :
    0 < signerId bound a :=
  (List.pairwise_cons.mp order).1 _ (List.mem_map_of_mem ha)

theorem signedMessage (hf : .fusaka ≤ fork) (ready : Ready top start)
    (valid : accepts (verifierAnswers top start) top.currentTarget.toU256.toNat hash
      (installed start top.currentTarget top.caller) sig) :
    SignedMessage top start hash sig := by
  obtain ⟨prior, last, parsed, order, checked, -⟩ := valid
  have all := fun a ha => signed hf ready (BitVec.isLt _) parsed ha
    (positive order ha) (checked a ha)
  intro xs x parse
  obtain ⟨rfl, rfl⟩ := List.append_singleton_inj.mp (uniqueParse parsed parse)
  exact ⟨fun a ha => all a (List.mem_append_left _ ha),
    all last (List.mem_append_right _ (List.mem_singleton_self _))⟩

private theorem signedOpApprovals (hf : .fusaka ≤ fork) (ready : Ready top start)
    {proposal final : Nat} (hp : proposal < 2 ^ 256) (hb : final < 2 ^ 256)
    (valid : opApprovals (verifierAnswers top start) cfg proposal final sig) :
    SignedApprovals top start cfg proposal final sig := by
  obtain ⟨-, prior, last, parsed, order, checked, pos, weight, check, -⟩ := valid
  intro xs x parse
  obtain ⟨rfl, rfl⟩ := List.append_singleton_inj.mp (uniqueParse parsed parse)
  exact ⟨fun a ha =>
    signed hf ready hp parsed (List.mem_append_left _ ha) (positive order ha) (checked a ha),
    signed hf ready hb parsed (List.mem_append_right _ (List.mem_singleton_self _))
      pos ⟨weight, check⟩⟩

/-- The encoded root and sibling count determine the root and next offset uniquely. -/
private theorem uniqueProof {offset leaf root root' next next' : Nat}
    (p : merkleProof sig offset leaf root next) (q : merkleProof sig offset leaf root' next') :
    root = root' ∧ next = next' :=
  ⟨p.1.trans q.1.symm, p.2.1.trans q.2.1.symm⟩

theorem signedOp (hf : .fusaka ≤ fork) (ready : Ready top start) {op : PackedUserOperation}
    (valid : acceptsOp (verifierAnswers top start) start top.currentTarget top.caller
      top.blockEnv.chainId.toNat op hash) : SignedOp top start op hash := by
  by_cases batch : byteAtOrZero op.signature 0 = 0xff
  · simp only [acceptsOp, SignedOp, batch, ↓reduceIte] at valid ⊢
    obtain ⟨root, mid, proposalRoot, next, first, second, checked⟩ := valid
    intro r m pr n first' second'
    obtain ⟨rfl, rfl⟩ := uniqueProof first first'
    obtain ⟨rfl, rfl⟩ := uniqueProof second second'
    exact signedOpApprovals hf ready (BitVec.isLt _) (BitVec.isLt _) checked
  · simp only [acceptsOp, SignedOp, batch, ↓reduceIte] at valid ⊢
    exact signedOpApprovals hf ready (BitVec.isLt _) (BitVec.isLt _) valid

end WeightedSignatures
