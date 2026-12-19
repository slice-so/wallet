import WeightedValidator.Spec

namespace WeightedValidator

/-- The remaining checks of _verifyUserOp. The seen identifiers are the filled prefix of
proposalSigners. Only the last approval uses the final digest and the duplicate scan. -/
inductive OpChecked (answers : Nat → ByteArray → Bool) (cfg : Configuration)
    (proposal final : Nat) : List Nat → Nat → Nat → List Approval → Prop where
  | last {seen prev total a} :
      0 < signerId final a → 0 < cfg.weight (signerId final a) → confirmed answers final a →
      cfg.threshold ≤ total + (if signerId final a ∈ seen then 0 else cfg.weight (signerId final a)) →
      OpChecked answers cfg proposal final seen prev total [a]
  | more {seen prev total a rest} :
      prev < signerId proposal a → 0 < cfg.weight (signerId proposal a) →
      confirmed answers proposal a →
      OpChecked answers cfg proposal final (seen ++ [signerId proposal a]) (signerId proposal a)
        (total + cfg.weight (signerId proposal a)) rest →
      OpChecked answers cfg proposal final seen prev total (a :: rest)

variable {answers : Nat → ByteArray → Bool} {cfg : Configuration} {proposal final prev total : Nat}
  {seen : List Nat} {items : List Approval}

/-- The proposal signers are strictly increasing. The final signer can occur among them. -/
theorem OpChecked.summary (h : OpChecked answers cfg proposal final seen prev total items) :
    ∃ prior last, items = prior ++ [last] ∧
      let ids := prior.map (signerId proposal)
      let id := signerId final last
      (prev :: ids).Pairwise (· < ·) ∧
      (∀ a ∈ prior, 0 < cfg.weight (signerId proposal a) ∧ confirmed answers proposal a) ∧
      0 < id ∧ 0 < cfg.weight id ∧ confirmed answers final last ∧
      cfg.threshold ≤ total + (ids.map cfg.weight).sum +
        (if id ∈ seen ++ ids then 0 else cfg.weight id) := by
  induction h with
  | @last seen prev total a ha hw hc ht =>
    refine ⟨[], a, rfl, ?_⟩
    simp [ha, hw, hc, ht]
  | @more seen prev total a rest ha hw hc _ ih =>
    obtain ⟨prior, last, eq, order, valid, positive, weight, check, bound⟩ := ih
    refine ⟨a :: prior, last, by rw [eq]; rfl, ?_, ?_, positive, weight, check, ?_⟩
    · rw [List.map_cons, List.pairwise_cons]
      refine ⟨?_, order⟩
      intro id hid
      rcases List.mem_cons.mp hid with rfl | hin
      · exact ha
      · exact Nat.lt_trans ha ((List.pairwise_cons.mp order).1 id hin)
    · intro x hx
      rcases List.mem_cons.mp hx with rfl | hin
      · exact ⟨hw, hc⟩
      · exact valid x hin
    · simpa only [List.map_cons, List.sum_cons, Nat.add_assoc, List.append_assoc,
        List.singleton_append] using bound

/-- For any count, the checks from an empty proposalSigners prefix imply opApprovals. -/
theorem opApprovals_of_checked {signature : ByteArray} (ht : 0 < cfg.threshold)
    (hp : Parsed signature 0 items) (hc : OpChecked answers cfg proposal final [] 0 0 items) :
    opApprovals answers cfg proposal final signature := by
  obtain ⟨prior, last, rfl, checks⟩ := hc.summary
  exact ⟨ht, prior, last, hp, by simpa only [Nat.zero_add, List.nil_append] using checks⟩

end WeightedValidator
