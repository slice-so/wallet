import AuthorizationRevocationRegistry.Assumptions

/-!
# What the effects of a call keep

Consequences of `Writes`, `Revokes` and `Advances` (`Spec.lean`) and of a state that reads as
another, for the two readings of storage, `isRevoked` and `epochOf`. A write to the slot of a
revocation leaves it revoked, so a revocation needs no other slot to differ from it; a write to
another mapping's slot keeps a reading only where the two slots differ, which each lemma takes as
a hypothesis: nothing here says that different keys have different Keccak-256 slots.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (U256 Address)
open EthLib.Execution.Blocks (Log)
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)

variable {before after : TransactionState} {logs logs' : Array Log} {registry : Address}

/-- The slots of the two mappings are words. -/
theorem revokedSlot_lt (issuer id : Nat) : revokedSlot issuer id < 2 ^ 256 := BitVec.isLt _

theorem epochSlot_lt (issuer : Nat) : epochSlot issuer < 2 ^ 256 := BitVec.isLt _

/-- Two words with the same key are the same word. -/
theorem slotKey_inj {a b : Nat} (ha : a < 2 ^ 256) (hb : b < 2 ^ 256)
    (h : slotKey a = slotKey b) : a = b := by
  have := congrArg BitVec.toNat (U256.toBeBytes_inj h)
  rwa [BitVec.toNat_ofNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt ha, Nat.mod_eq_of_lt hb] at this

/-- A state that reads as another holds the same word at every slot. -/
theorem slotWord_of_readsAs (h : ReadsAs after before) (slot : Nat) :
    slotWord after registry slot = slotWord before registry slot := by
  unfold slotWord
  rw [(h.1 registry List.not_mem_nil).2.1]

theorem isRevoked_of_readsAs (h : ReadsAs after before) (issuer id : Nat) :
    isRevoked after registry issuer id = isRevoked before registry issuer id := by
  unfold isRevoked
  rw [slotWord_of_readsAs h]

theorem epochOf_of_readsAs (h : ReadsAs after before) (issuer : Nat) :
    epochOf after registry issuer = epochOf before registry issuer := by
  unfold epochOf
  rw [slotWord_of_readsAs h]

/-- A write keeps the word at every other slot of the account. -/
theorem Writes.other {slot value other : Nat} (h : Writes before after registry slot value)
    (hslot : slot < 2 ^ 256) (hother : other < 2 ^ 256) (hne : other ≠ slot) :
    slotWord after registry other = slotWord before registry other := by
  unfold slotWord
  rw [h.storage registry (slotKey other) (.inr fun hk => hne (slotKey_inj hother hslot hk))]

variable {issuer id : Nat}

/-- A revocation leaves the identifier revoked. -/
theorem Revokes.revoked (h : Revokes before after logs logs' registry issuer id) :
    isRevoked after registry issuer id = true := by
  unfold isRevoked
  rw [h.writes.written]
  simp

/-- A revocation keeps every revocation. -/
theorem Revokes.keeps (h : Revokes before after logs logs' registry issuer id) {i j : Nat}
    (hr : isRevoked before registry i j = true) : isRevoked after registry i j = true := by
  by_cases hs : revokedSlot i j = revokedSlot issuer id
  · unfold isRevoked
    rw [hs, h.writes.written]
    simp
  · unfold isRevoked
    rw [h.writes.other (revokedSlot_lt _ _) (revokedSlot_lt _ _) hs]
    exact hr

/-- A revocation changes the reading of an identifier only at its own slot. -/
theorem Revokes.slot_of_changed (h : Revokes before after logs logs' registry issuer id)
    {i j : Nat} (hc : isRevoked after registry i j ≠ isRevoked before registry i j) :
    revokedSlot i j = revokedSlot issuer id := by
  apply Classical.byContradiction
  intro hs
  apply hc
  unfold isRevoked
  rw [h.writes.other (revokedSlot_lt _ _) (revokedSlot_lt _ _) hs]

/-- A revocation keeps the epoch of an issuer whose slot is not the one it writes. -/
theorem Revokes.epoch (h : Revokes before after logs logs' registry issuer id) {i : Nat}
    (hs : epochSlot i ≠ revokedSlot issuer id) :
    epochOf after registry i = epochOf before registry i := by
  unfold epochOf
  rw [h.writes.other (revokedSlot_lt _ _) (epochSlot_lt _) hs]

/-- An advance adds one to the epoch of the issuer. -/
theorem Advances.advanced (h : Advances before after logs logs' registry issuer) :
    epochOf after registry issuer = epochOf before registry issuer + 1 := by
  have hr := h.room
  unfold epochOf at hr ⊢
  rw [h.writes.written]
  omega

/-- An advance keeps the epoch of an issuer with another slot. -/
theorem Advances.other (h : Advances before after logs logs' registry issuer) {i : Nat}
    (hs : epochSlot i ≠ epochSlot issuer) :
    epochOf after registry i = epochOf before registry i := by
  unfold epochOf
  rw [h.writes.other (epochSlot_lt _) (epochSlot_lt _) hs]

/-- An advance lowers no epoch. -/
theorem Advances.le (h : Advances before after logs logs' registry issuer) (i : Nat) :
    epochOf before registry i ≤ epochOf after registry i := by
  by_cases hs : epochSlot i = epochSlot issuer
  · have ha := h.advanced
    unfold epochOf at ha ⊢
    rw [hs]
    omega
  · exact Nat.le_of_eq (h.other hs).symm

/-- An advance changes the epoch of an issuer only at its own slot, and then by one. -/
theorem Advances.slot_of_changed (h : Advances before after logs logs' registry issuer)
    {i : Nat} (hc : epochOf after registry i ≠ epochOf before registry i) :
    epochSlot i = epochSlot issuer ∧
      epochOf after registry i = epochOf before registry i + 1 := by
  have hs : epochSlot i = epochSlot issuer := by
    apply Classical.byContradiction
    intro hs
    exact hc (h.other hs)
  refine ⟨hs, ?_⟩
  have ha := h.advanced
  unfold epochOf at ha ⊢
  rw [hs]
  exact ha

/-- An advance keeps the reading of an identifier whose slot is not the one it writes. -/
theorem Advances.revoked (h : Advances before after logs logs' registry issuer) {i j : Nat}
    (hs : revokedSlot i j ≠ epochSlot issuer) :
    isRevoked after registry i j = isRevoked before registry i j := by
  unfold isRevoked
  rw [h.writes.other (epochSlot_lt _) (revokedSlot_lt _ _) hs]

end AuthorizationRevocationRegistry
