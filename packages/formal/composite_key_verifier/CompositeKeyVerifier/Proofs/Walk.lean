import CompositeKeyVerifier.Spec

/-!
# The loop of `_verify` as a function, and `accepts`

`walk` is the loop of `_verify` over the members of the key, with the check of a member left as a
parameter `check member entrySignature`: it reads the key and the signature as the contract does,
lazily, one member and at most one entry at a time, and returns what `_verify` returns.
`verifyWalk` adds the header.

`walk_iff_accepts` and `verifyWalk_iff_accepts`: with the check that `signs` gives, the walk
returns `true` exactly when `accepts` holds. The eager parse of `Spec.lean` and the lazy walk agree:
a member must parse even once `threshold` entries are used, an entry is used only when fewer than
`threshold` members have signed, the signature has bytes left and the entry's index is the
member's, and at the end exactly `threshold` members have signed and no byte of the signature is
left. `walk_mono` and `accepts_of_walk` carry a weaker check to `accepts`.
-/

namespace CompositeKeyVerifier

open EthLib.Base (byteAtOrZero)
open BytecodeLogic

/-- The loop of `_verify`, from the member of index `i` at byte `memberAt` of the key, with `n`
members left, the next entry at byte `signatureAt` of the signature, and `signed` members that
signed: what `_verify` returns. -/
def walk (check : ByteArray → ByteArray → Bool) (key signature : ByteArray) (threshold : Nat) :
    (n i memberAt signatureAt signed : Nat) → Bool
  | 0, _, _, signatureAt, signed => decide (signed = threshold ∧ signatureAt = signature.size)
  | n + 1, i, memberAt, signatureAt, signed =>
    if key.size < memberAt + 2 then false
    else if key.size < memberAt + 2 + beAt key memberAt 2 ∨ beAt key memberAt 2 < 20 then false
    else if beAt key memberAt 2 = 20 ∧ beAt key (memberAt + 2) 20 = 0 then false
    else if signed < threshold ∧ signatureAt < signature.size ∧
        (byteAtOrZero signature signatureAt).toNat = i then
      if signature.size < signatureAt + 3 then false
      else if signature.size < signatureAt + 3 + beAt signature (signatureAt + 1) 2 then false
      else if check (slice key (memberAt + 2) (memberAt + 2 + beAt key memberAt 2))
          (slice signature (signatureAt + 3)
            (signatureAt + 3 + beAt signature (signatureAt + 1) 2)) then
        walk check key signature threshold n (i + 1) (memberAt + 2 + beAt key memberAt 2)
          (signatureAt + 3 + beAt signature (signatureAt + 1) 2) (signed + 1)
      else false
    else walk check key signature threshold n (i + 1) (memberAt + 2 + beAt key memberAt 2)
      signatureAt signed

/-- `_verify`: the header of the key, then the loop over its `count` members from byte 2. -/
def verifyWalk (check : ByteArray → ByteArray → Bool) (key signature : ByteArray) : Bool :=
  if key.size < 2 then false
  else if (byteAtOrZero key 0).toNat = 0 ∨
      (byteAtOrZero key 1).toNat < (byteAtOrZero key 0).toNat then false
  else walk check key signature (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat 0 2 0 0

/-! ## The entries and the order of their indices -/

theorem parseEntries_of_le {signature : ByteArray} {a : Nat} (h : signature.size ≤ a) :
    parseEntries signature a = some [] := by
  rw [parseEntries]
  simp [h]

theorem parseEntries_of_lt {signature : ByteArray} {a : Nat} (h : a < signature.size) :
    parseEntries signature a =
      if signature.size < a + 3 + beAt signature (a + 1) 2 then none
      else (parseEntries signature (a + 3 + beAt signature (a + 1) 2)).map
        (fun rest => ((byteAtOrZero signature a).toNat,
          slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) :: rest) := by
  rw [parseEntries]
  simp [Nat.not_le.mpr h]

/-- The first entry is the one at `a`: `a` is inside the signature, and its index is the byte
there. -/
theorem parseEntries_cons {signature : ByteArray} {a : Nat} {e : Nat × ByteArray}
    {rest : List (Nat × ByteArray)} (h : parseEntries signature a = some (e :: rest)) :
    a < signature.size ∧ e.1 = (byteAtOrZero signature a).toNat := by
  by_cases ha : a < signature.size
  · refine ⟨ha, ?_⟩
    rw [parseEntries_of_lt ha] at h
    split at h
    · cases h
    · obtain ⟨r, -, hr⟩ := Option.map_eq_some_iff.mp h
      cases hr
      rfl
  · rw [parseEntries_of_le (by omega)] at h
    cases h

theorem Ascending.lt_of_mem : ∀ {x : Nat} {l : List Nat}, Ascending (x :: l) → ∀ y ∈ l, x < y
  | _, [], _, _, hy => by simp at hy
  | _, _ :: _, h, y, hy => by
    obtain ⟨hxb, hr⟩ := h
    rcases List.mem_cons.mp hy with rfl | hy
    · exact hxb
    · exact Nat.lt_trans hxb (Ascending.lt_of_mem hr y hy)

theorem ascending_cons_iff {x : Nat} {l : List Nat} :
    Ascending (x :: l) ↔ (∀ y ∈ l, x < y) ∧ Ascending l := by
  constructor
  · intro h
    refine ⟨Ascending.lt_of_mem h, ?_⟩
    cases l with
    | nil => trivial
    | cons b rest => exact h.2
  · rintro ⟨hlt, h⟩
    cases l with
    | nil => trivial
    | cons b rest => exact ⟨hlt b List.mem_cons_self, h⟩

theorem exists_getElem?_iff {α : Type} {l : List α} {k : Nat} {P : α → Prop} :
    (∃ x, l[k]? = some x ∧ P x) ↔ ∃ h : k < l.length, P l[k] := by
  constructor
  · rintro ⟨x, hx, hp⟩
    obtain ⟨h, rfl⟩ := List.getElem?_eq_some_iff.mp hx
    exact ⟨h, hp⟩
  · rintro ⟨h, hp⟩
    exact ⟨_, List.getElem?_eq_getElem h, hp⟩

/-! ## What the walk checks, eagerly -/

/-- From the member of index `i` at byte `m`, with `n` members left, the entry at byte `a` and `s`
members that signed: the members left parse, the entries left parse, there are `threshold - s` of
them with ascending indices, each index is `i` or above, names a member left, and that member's
`check` of the entry's signature passes. -/
def Matches (check : ByteArray → ByteArray → Bool) (key signature : ByteArray)
    (threshold n i m a s : Nat) : Prop :=
  ∃ members entries, parseMembers key n m = some members ∧
    parseEntries signature a = some entries ∧ s + entries.length = threshold ∧
    Ascending (entries.map (·.1)) ∧
    ∀ e ∈ entries, i ≤ e.1 ∧ ∃ member, members[e.1 - i]? = some member ∧ check member e.2 = true

variable {check : ByteArray → ByteArray → Bool} {key signature : ByteArray} {threshold : Nat}

/-- `Matches` once the member at `m` parses, as `M`, and the members after it start at `m'`. -/
theorem matches_member {n i m a s m' : Nat} {M : ByteArray}
    (hpm : parseMembers key (n + 1) m = (parseMembers key n m').map (M :: ·)) :
    Matches check key signature threshold (n + 1) i m a s ↔
      ∃ members entries, parseMembers key n m' = some members ∧
        parseEntries signature a = some entries ∧ s + entries.length = threshold ∧
        Ascending (entries.map (·.1)) ∧
        ∀ e ∈ entries, i ≤ e.1 ∧
          ∃ member, (M :: members)[e.1 - i]? = some member ∧ check member e.2 = true := by
  unfold Matches
  rw [hpm]
  constructor
  · rintro ⟨members, entries, hm, rest⟩
    obtain ⟨ms, hms, rfl⟩ := Option.map_eq_some_iff.mp hm
    exact ⟨ms, entries, hms, rest⟩
  · rintro ⟨ms, entries, hms, rest⟩
    exact ⟨M :: ms, entries, by rw [hms]; rfl, rest⟩

/-- The member at index `k + 1` of `M :: members` from `i` is the member at `k` from `i + 1`. -/
theorem getElem?_shift {M : ByteArray} {members : List ByteArray} {i k : Nat} (h : i + 1 ≤ k) :
    (M :: members)[k - i]? = members[k - (i + 1)]? := by
  rw [show k - i = k - (i + 1) + 1 by omega, List.getElem?_cons_succ]

/-- An entry used at member `i`: `Matches` holds when `M` signs and `Matches` holds from the next
member and entry. -/
theorem matches_take {n i m a s m' a' : Nat} {M S : ByteArray}
    (hpm : parseMembers key (n + 1) m = (parseMembers key n m').map (M :: ·))
    (hpe : parseEntries signature a = (parseEntries signature a').map ((i, S) :: ·)) :
    Matches check key signature threshold (n + 1) i m a s ↔
      check M S = true ∧ Matches check key signature threshold n (i + 1) m' a' (s + 1) := by
  rw [matches_member hpm]
  unfold Matches
  constructor
  · rintro ⟨ms, entries, hms, he, hlen, hasc, hall⟩
    rw [hpe] at he
    obtain ⟨es, hes, rfl⟩ := Option.map_eq_some_iff.mp he
    obtain ⟨-, member, hm, hc⟩ := hall (i, S) List.mem_cons_self
    simp only [Nat.sub_self, List.getElem?_cons_zero, Option.some.injEq] at hm
    subst hm
    refine ⟨hc, ms, es, hms, hes, by simp at hlen; omega, ?_, fun e he => ?_⟩
    · exact (ascending_cons_iff.mp hasc).2
    · have hlt := (ascending_cons_iff.mp hasc).1 e.1 (List.mem_map_of_mem he)
      obtain ⟨-, member, hm, hc⟩ := hall e (List.mem_cons_of_mem _ he)
      rw [getElem?_shift hlt] at hm
      exact ⟨hlt, member, hm, hc⟩
  · rintro ⟨hc, ms, es, hms, hes, hlen, hasc, hall⟩
    refine ⟨ms, (i, S) :: es, hms, by rw [hpe, hes]; rfl, by simp; omega, ?_, ?_⟩
    · exact ascending_cons_iff.mpr ⟨fun y hy => by
        obtain ⟨e, he, rfl⟩ := List.mem_map.mp hy
        exact (hall e he).1, hasc⟩
    · intro e he
      rcases List.mem_cons.mp he with rfl | he
      · exact ⟨Nat.le_refl _, M, by simp, hc⟩
      · obtain ⟨hle, member, hm, hc⟩ := hall e he
        exact ⟨by omega, member, by rw [getElem?_shift hle]; exact hm, hc⟩

/-- A member passed over: when no entry is used at member `i`, `Matches` holds exactly when it
holds from the next member. -/
theorem matches_skip {n i m a s m' : Nat} {M : ByteArray}
    (hpm : parseMembers key (n + 1) m = (parseMembers key n m').map (M :: ·))
    (hskip : ¬(s < threshold ∧ a < signature.size ∧ (byteAtOrZero signature a).toNat = i)) :
    Matches check key signature threshold (n + 1) i m a s ↔
      Matches check key signature threshold n (i + 1) m' a s := by
  rw [matches_member hpm]
  unfold Matches
  constructor
  · rintro ⟨ms, entries, hms, he, hlen, hasc, hall⟩
    refine ⟨ms, entries, hms, he, hlen, hasc, fun e hmem => ?_⟩
    obtain ⟨hle, member, hm, hc⟩ := hall e hmem
    -- No entry has the index `i`: it would be the first, and used at member `i`.
    have hne : e.1 ≠ i := by
      intro hei
      cases entries with
      | nil => cases hmem
      | cons e0 rest =>
        obtain ⟨ha, h0⟩ := parseEntries_cons he
        rcases List.mem_cons.mp hmem with rfl | hrest
        · exact hskip ⟨by simp at hlen; omega, ha, by rw [← h0, hei]⟩
        · have h5 : e0.1 < e.1 := (ascending_cons_iff.mp hasc).1 e.1 (List.mem_map_of_mem hrest)
          have h6 : i ≤ e0.1 := (hall e0 List.mem_cons_self).1
          omega
    have hlt : i + 1 ≤ e.1 := by omega
    rw [getElem?_shift hlt] at hm
    exact ⟨hlt, member, hm, hc⟩
  · rintro ⟨ms, entries, hms, he, hlen, hasc, hall⟩
    refine ⟨ms, entries, hms, he, hlen, hasc, fun e hmem => ?_⟩
    obtain ⟨hle, member, hm, hc⟩ := hall e hmem
    exact ⟨by omega, member, by rw [getElem?_shift hle]; exact hm, hc⟩

/-- The member at `m` parses: what `parseMembers` gives from it. -/
theorem parseMembers_succ {n m : Nat}
    (h1 : ¬(key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20))
    (h2 : ¬(beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0)) :
    parseMembers key (n + 1) m = (parseMembers key n (m + 2 + beAt key m 2)).map
      (slice key (m + 2) (m + 2 + beAt key m 2) :: ·) := by
  simp only [parseMembers, h1, h2, ↓reduceIte]

/-! ## The walk is `Matches` -/

/-- From any point of the loop with at most `threshold` members signed and the next entry inside
the signature or at its end, the walk returns `true` exactly when `Matches` holds. -/
theorem walk_iff (check : ByteArray → ByteArray → Bool) (key signature : ByteArray)
    (threshold : Nat) : ∀ n i m a s, s ≤ threshold → a ≤ signature.size →
      (walk check key signature threshold n i m a s = true ↔
        Matches check key signature threshold n i m a s) := by
  intro n
  induction n with
  | zero =>
    intro i m a s _ ha
    simp only [walk, Matches, parseMembers, Option.some.injEq, decide_eq_true_eq]
    constructor
    · rintro ⟨rfl, rfl⟩
      exact ⟨[], [], rfl, parseEntries_of_le (Nat.le_refl _), by simp, trivial, by simp⟩
    · rintro ⟨members, entries, rfl, he, hlen, -, hall⟩
      cases entries with
      | cons e rest =>
        obtain ⟨-, member, hm, -⟩ := hall e List.mem_cons_self
        simp at hm
      | nil =>
        refine ⟨by simpa using hlen, ?_⟩
        refine Nat.le_antisymm ha (Nat.not_lt.mp fun hlt => ?_)
        rw [parseEntries_of_lt hlt] at he
        split at he
        · cases he
        · obtain ⟨r, -, hr⟩ := Option.map_eq_some_iff.mp he
          cases hr
  | succ n ih =>
    intro i m a s hs ha
    by_cases h1 : key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20
    · have hw : walk check key signature threshold (n + 1) i m a s = false := by
        simp [walk, h1]
      have hp : parseMembers key (n + 1) m = none := by simp [parseMembers, h1]
      rw [hw]
      simp [Matches, hp]
    by_cases h2 : beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0
    · have hw : walk check key signature threshold (n + 1) i m a s = false := by
        simp [walk, h2]
      have hp : parseMembers key (n + 1) m = none := by simp [parseMembers, h2]
      rw [hw]
      simp [Matches, hp]
    have h0 : ¬key.size < m + 2 := by omega
    have hpm := parseMembers_succ (n := n) h1 h2
    by_cases hc : s < threshold ∧ a < signature.size ∧ (byteAtOrZero signature a).toNat = i
    · obtain ⟨hst, has, hai⟩ := hc
      by_cases h3 : signature.size < a + 3 + beAt signature (a + 1) 2
      · have hw : walk check key signature threshold (n + 1) i m a s = false := by
          simp only [walk, h0, h1, h2, hst, has, hai, h3, and_self, ↓reduceIte, ite_self]
        have hp : parseEntries signature a = none := by
          rw [parseEntries_of_lt has]; simp [h3]
        rw [hw]
        simp [Matches, hp]
      have h4 : ¬signature.size < a + 3 := by omega
      have hpe : parseEntries signature a = (parseEntries signature
          (a + 3 + beAt signature (a + 1) 2)).map
          ((i, slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) :: ·) := by
        rw [parseEntries_of_lt has, hai]
        simp [h3]
      rw [matches_take hpm hpe]
      by_cases hck : check (slice key (m + 2) (m + 2 + beAt key m 2))
          (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) = true
      · have hw : walk check key signature threshold (n + 1) i m a s =
            walk check key signature threshold n (i + 1) (m + 2 + beAt key m 2)
              (a + 3 + beAt signature (a + 1) 2) (s + 1) := by
          simp only [walk, h0, h1, h2, hst, has, hai, h3, h4, hck, and_self, ↓reduceIte]
        rw [hw, ih _ _ _ _ (by omega) (by omega)]
        simp [hck]
      · have hw : walk check key signature threshold (n + 1) i m a s = false := by
          simp only [walk, h0, h1, h2, hst, has, hai, h3, h4, hck, and_self, ↓reduceIte,
            Bool.false_eq_true]
        rw [hw]
        simp [hck]
    · have hw : walk check key signature threshold (n + 1) i m a s =
          walk check key signature threshold n (i + 1) (m + 2 + beAt key m 2) a s := by
        simp only [walk, h0, h1, h2, hc, ↓reduceIte]
      rw [hw, ih _ _ _ _ hs ha, matches_skip hpm hc]

/-! ## The walk and `accepts` -/

/-- With a valid header (two bytes at least, a threshold `t` from 1 to the count `c`), the walk
from the first member with the check that `signs` gives returns `true` exactly when `accepts`
holds. -/
theorem walk_iff_accepts (answers : Nat → ByteArray → Bool) (self hash : Nat)
    (key signature : ByteArray) (h2 : 2 ≤ key.size) (h1 : 1 ≤ (byteAtOrZero key 0).toNat)
    (hc : (byteAtOrZero key 0).toNat ≤ (byteAtOrZero key 1).toNat) :
    walk (fun member entry => signs answers member (digest self hash) entry) key signature
        (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat 0 2 0 0 = true ↔
      accepts answers self key hash signature := by
  rw [walk_iff _ _ _ _ _ _ _ _ _ (Nat.zero_le _) (Nat.zero_le signature.size)]
  unfold Matches accepts
  simp only [Nat.zero_add, Nat.sub_zero, Nat.zero_le, true_and]
  constructor
  · rintro ⟨members, entries, hm, he, hlen, hasc, hall⟩
    exact ⟨h2, h1, hc, members, entries, hm, he, hlen, hasc,
      fun e he => exists_getElem?_iff.mp (hall e he)⟩
  · rintro ⟨-, -, -, members, entries, hm, he, hlen, hasc, hall⟩
    exact ⟨members, entries, hm, he, hlen, hasc, fun e he => exists_getElem?_iff.mpr (hall e he)⟩

/-- `_verify` with the check that `signs` gives returns `true` exactly when `accepts` holds. -/
theorem verifyWalk_iff_accepts (answers : Nat → ByteArray → Bool) (self hash : Nat)
    (key signature : ByteArray) :
    verifyWalk (fun member entry => signs answers member (digest self hash) entry) key
        signature = true ↔ accepts answers self key hash signature := by
  unfold verifyWalk
  by_cases h2 : key.size < 2
  · simp only [h2, ↓reduceIte, Bool.false_eq_true, false_iff]
    exact fun h => absurd h.1 (by omega)
  by_cases hh : (byteAtOrZero key 0).toNat = 0 ∨
      (byteAtOrZero key 1).toNat < (byteAtOrZero key 0).toNat
  · simp only [h2, hh, ↓reduceIte, Bool.false_eq_true, false_iff]
    exact fun h => by have := h.2.1; have := h.2.2.1; omega
  simp only [h2, hh, ↓reduceIte]
  exact walk_iff_accepts answers self hash key signature (by omega) (by omega) (by omega)

/-- A weaker check gives a weaker walk. -/
theorem walk_mono {check check' : ByteArray → ByteArray → Bool}
    (h : ∀ member entry, check member entry = true → check' member entry = true)
    (key signature : ByteArray) (threshold : Nat) :
    ∀ n i m a s, walk check key signature threshold n i m a s = true →
      walk check' key signature threshold n i m a s = true := by
  intro n
  induction n with
  | zero => exact fun _ _ _ _ hw => hw
  | succ n ih =>
    intro i m a s hw
    simp only [walk] at hw ⊢
    split at hw
    · cases hw
    rename_i h0
    simp only [h0, ↓reduceIte]
    split at hw
    · cases hw
    rename_i h1
    simp only [h1, ↓reduceIte]
    split at hw
    · cases hw
    rename_i h2
    simp only [h2, ↓reduceIte]
    split at hw
    · rename_i hc
      simp only [hc, and_self, ↓reduceIte]
      split at hw
      · cases hw
      rename_i h3
      simp only [h3, ↓reduceIte]
      split at hw
      · cases hw
      rename_i h4
      simp only [h4, ↓reduceIte]
      split at hw
      · rename_i hck
        simp only [h _ _ hck, ↓reduceIte]
        exact ih _ _ _ _ hw
      · cases hw
    · rename_i hc
      simp only [hc, ↓reduceIte]
      exact ih _ _ _ _ hw

/-- When each check that passes implies that the member signs, a walk from the first member that
returns `true` gives `accepts`. -/
theorem accepts_of_walk {answers : Nat → ByteArray → Bool} {self hash : Nat}
    {key signature : ByteArray} {check : ByteArray → ByteArray → Bool}
    (hcheck : ∀ member entry, check member entry = true →
      signs answers member (digest self hash) entry = true)
    (h2 : 2 ≤ key.size) (h1 : 1 ≤ (byteAtOrZero key 0).toNat)
    (hc : (byteAtOrZero key 0).toNat ≤ (byteAtOrZero key 1).toNat)
    (hw : walk check key signature (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat 0 2 0 0
      = true) :
    accepts answers self key hash signature :=
  (walk_iff_accepts answers self hash key signature h2 h1 hc).mp
    (walk_mono hcheck key signature _ _ _ _ _ _ hw)

/-- `accepts_of_walk` for `_verify` with its header. -/
theorem accepts_of_verifyWalk {answers : Nat → ByteArray → Bool} {self hash : Nat}
    {key signature : ByteArray} {check : ByteArray → ByteArray → Bool}
    (hcheck : ∀ member entry, check member entry = true →
      signs answers member (digest self hash) entry = true)
    (hw : verifyWalk check key signature = true) :
    accepts answers self key hash signature := by
  unfold verifyWalk at hw
  by_cases h2 : key.size < 2
  · simp [h2] at hw
  by_cases hh : (byteAtOrZero key 0).toNat = 0 ∨
      (byteAtOrZero key 1).toNat < (byteAtOrZero key 0).toNat
  · simp [h2, hh] at hw
  simp only [h2, hh, ↓reduceIte] at hw
  exact accepts_of_walk hcheck (by omega) (by omega) (by omega) hw

end CompositeKeyVerifier
