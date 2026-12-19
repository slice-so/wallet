import WeightedValidator.Spec

namespace WeightedValidator

/-- Local facts needed from each iteration of _verifySorted. The indices are the previous
signer, the accumulated weight before this approval and the approvals still to check. -/
inductive Checked (answers : Nat → ByteArray → Bool) (bound : Nat) (cfg : Configuration) :
    Nat → Nat → List Approval → Prop where
  | last {prev total a} :
      prev < signerId bound a → 0 < cfg.weight (signerId bound a) → confirmed answers bound a →
      total < cfg.threshold → cfg.threshold ≤ total + cfg.weight (signerId bound a) →
      Checked answers bound cfg prev total [a]
  | more {prev total a rest} :
      prev < signerId bound a → 0 < cfg.weight (signerId bound a) → confirmed answers bound a →
      total + cfg.weight (signerId bound a) < cfg.threshold →
      Checked answers bound cfg (signerId bound a) (total + cfg.weight (signerId bound a)) rest →
      Checked answers bound cfg prev total (a :: rest)

variable {answers : Nat → ByteArray → Bool} {bound prev total : Nat}
  {cfg : Configuration} {items : List Approval}

theorem Checked.summary (h : Checked answers bound cfg prev total items) :
    (prev :: items.map (signerId bound)).Pairwise (· < ·) ∧
    (∀ a ∈ items, 0 < cfg.weight (signerId bound a) ∧ confirmed answers bound a) ∧
    ∃ prior last, items = prior ++ [last] ∧
      let before := total + (prior.map (fun a => cfg.weight (signerId bound a))).sum
      before < cfg.threshold ∧ cfg.threshold ≤ before + cfg.weight (signerId bound last) := by
  induction h with
  | @last prev total a ha hw hc ht hr =>
    refine ⟨by simp [ha], by simp [hw, hc], [], a, rfl, ?_⟩
    simpa using And.intro ht hr
  | @more prev total a rest ha hw hc _ _ ih =>
    obtain ⟨order, valid, prior, last, eq, sums⟩ := ih
    refine ⟨?_, ?_, a :: prior, last, by rw [eq]; rfl, ?_⟩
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
    · simpa only [List.map_cons, List.sum_cons, Nat.add_assoc] using sums

/-- A complete parse and the local checks imply the specification for every approval count. -/
theorem accepts_of_checked {self hash : Nat} {signature : ByteArray}
    (hp : Parsed signature 0 items)
    (hc : Checked answers (digest self hash cfg.installHash) cfg 0 0 items) :
    accepts answers self hash cfg signature := by
  obtain ⟨order, valid, prior, last, rfl, sums⟩ := hc.summary
  exact ⟨prior, last, hp, order, valid, by simpa only [Nat.zero_add] using sums⟩

end WeightedValidator
