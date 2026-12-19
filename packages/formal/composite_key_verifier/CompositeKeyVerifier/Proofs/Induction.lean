import BytecodeLogic.Calldata
import CompositeKeyVerifier.Proofs.InductionRules
import CompositeKeyVerifier.Proofs.Walk
import CompositeKeyVerifier.Proofs.Tail
import BytecodeLogic.Frames

/-!
# The loop of `_verify`, over abstract checks of members

From the head of the loop of `_verify`, at any gas, with the shape of memory `Shape` and checks of
members that `MemberCheck` describes for addresses and for verifiers: every run that ends with no
error returns the word of refusal, or the word of acceptance when the walk (`Proofs/Walk.lean`)
with the same `check` returns `true`, and ends with a state and substate of `Rel`. The induction
is over the members left.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}
  {Rel : State.TransactionState → Substate → Prop} {message : Message fork}

/-! ## The walk, one member at a time -/

section Walk

variable {check : ByteArray → ByteArray → Bool} {key signature : ByteArray} {t : Nat}

theorem walk_take {n i m a s : Nat} (h0 : ¬key.size < m + 2)
    (h1 : ¬(key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20))
    (h2 : ¬(beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0))
    (hst : s < t) (has : a < signature.size) (hai : (byteAtOrZero signature a).toNat = i)
    (hfit : a + 3 + beAt signature (a + 1) 2 ≤ signature.size)
    (hck : check (slice key (m + 2) (m + 2 + beAt key m 2))
      (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) = true) :
    walk check key signature t (n + 1) i m a s =
      walk check key signature t n (i + 1) (m + 2 + beAt key m 2)
        (a + 3 + beAt signature (a + 1) 2) (s + 1) := by
  have h3 : ¬signature.size < a + 3 := by omega
  have h4 : ¬signature.size < a + 3 + beAt signature (a + 1) 2 := by omega
  simp only [walk, h0, h1, h2, hst, has, hai, h3, h4, hck, and_self, ↓reduceIte]

theorem walk_skip {n i m a s : Nat} (h0 : ¬key.size < m + 2)
    (h1 : ¬(key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20))
    (h2 : ¬(beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0))
    (hc : ¬(s < t ∧ a < signature.size ∧ (byteAtOrZero signature a).toNat = i)) :
    walk check key signature t (n + 1) i m a s =
      walk check key signature t n (i + 1) (m + 2 + beAt key m 2) a s := by
  simp only [walk, h0, h1, h2, hc, ↓reduceIte]

end Walk

/-! ## Ends -/

theorem ends_of_returned {st : State.TransactionState} {sub : Substate} {b : Bool}
    {Q : Evm fork Nat → Prop} (hR : Rel st sub)
    (hq : ∀ e, Ends Rel b e → Q e) {evm : Evm fork Nat} (h : Returned st sub b evm) :
    Safe bound runChild Q evm := by
  obtain ⟨h1, -, h3, h4, h5⟩ := h
  refine Safe.of_stopped h1 fun _ => hq _ ⟨by rw [h4, h5]; exact hR, ?_⟩
  cases b
  · exact .inl h3
  · exact .inr ⟨h3, rfl⟩

theorem ends_of_refusal {st : State.TransactionState} {sub : Substate} {b : Bool}
    (hR : Rel st sub) {evm : Evm fork Nat} (h : Returned st sub false evm) :
    Safe bound runChild (Ends Rel b) evm := by
  obtain ⟨h1, -, h3, h4, h5⟩ := h
  exact Safe.of_stopped h1 fun _ => ⟨by rw [h4, h5]; exact hR, .inl h3⟩

/-! ## The induction -/

/-- From the head of the loop at the member of index `i`, at byte `m` of the key, with the entry at
byte `a` of the signature and `s` members signed, `n` members left, the shape `Shape i`, a state and
substate of `Rel`, any return data and any gas: every run that ends with no error ends as `Ends`
says, with the walk from there. -/
theorem loop (hfork : .shapella ≤ fork) {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    {check : ByteArray → ByteArray → Bool} {t c dg : Nat}
    (haddr : MemberCheck bound runChild check Rel message key signature hash t c dg (· = 20))
    (hlong : MemberCheck bound runChild check Rel message key signature hash t c dg (20 < ·)) :
    ∀ n i m a s, c - i = n → i ≤ c → m ≤ key.size → a ≤ signature.size → s ≤ t →
    HeadBounds i s a m c t signature.size (sdOf key) key.size dg →
    ∀ (size : Nat) (facts : List (Nat × ByteArray)) (st : State.TransactionState)
      (sub : Substate) (rd : ByteArray) (evm : Evm fork Nat), Shape i size facts → Rel st sub →
    KnownAny CODE message 688 (headStack i s a m dg c t signature.size (sdOf key) hash key.size)
      size facts st sub rd evm →
    Safe bound runChild (Ends Rel (walk check key signature t n i m a s)) evm := by
  intro n
  induction n with
  | zero =>
    intro i m a s hn hi _ _ _ hb size facts st sub rd evm hM hR hK
    refine Safe.of_any (exit_shape hM hb (by omega)) (fun e he => ?_) hK
    exact ends_of_returned hR (fun _ h => by simpa [walk] using h) he
  | succ n ih =>
    intro i m a s hn hi hm ha hs hb size facts st sub rd evm hM hR hK
    have hic : i < c := by omega
    have hL := beAt2_lt message.data (m + 132)
    have hA := beAt20_lt message.data (m + 134)
    have hkb := hb.keyLen
    have hsb := hb.sigLen
    -- The key ends inside the member's length.
    by_cases h0 : key.size < m + 2
    · exact Safe.of_any (member_refuses_shape hfork hM hb hic rfl hL rfl hA (.inl h0))
        (fun e he => ends_of_refusal hR he) hK
    have e2 : beAt message.data (m + 132) 2 = beAt key m 2 := by
      rw [hdata, Nat.add_comm, beAt_key key hash signature (by omega)]
    -- The member does not parse.
    by_cases h1 : key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20
    · refine Safe.of_any (member_refuses_shape hfork hM hb hic rfl hL rfl hA ?_)
        (fun e he => ends_of_refusal hR he) hK
      rw [e2]
      rcases h1 with h | h
      · exact .inr (.inl h)
      · exact .inr (.inr (.inl h))
    have e20 : beAt message.data (m + 134) 20 = beAt key (m + 2) 20 := by
      rw [hdata, show m + 134 = 132 + (m + 2) by omega, beAt_key key hash signature (by omega)]
    by_cases h2 : beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0
    · refine Safe.of_any (member_refuses_shape hfork hM hb hic rfl hL rfl hA ?_)
        (fun e he => ends_of_refusal hR he) hK
      rw [e2, e20]
      exact .inr (.inr (.inr h2))
    -- The member parses; from `0x3cc`, the entry is used or the member passed over.
    have hLk : m + 2 + beAt key m 2 ≤ key.size := by omega
    have hLb := beAt2_lt key m
    have after : ∀ e, KnownAny CODE message 972
        (memberStack (m + 2 + beAt key m 2) i s a m dg c t signature.size (sdOf key) hash
          key.size) size facts st sub rd e →
        Safe bound runChild (Ends Rel (walk check key signature t (n + 1) i m a s)) e := by
      intro e hK972
      by_cases hC : s < t ∧ a < signature.size ∧ (byteAtOrZero signature a).toNat = i
      · obtain ⟨hst, has, hai⟩ := hC
        have hE : beAt message.data (a + sdOf key) 32 / 2 ^ 248 = i := by
          rw [hdata, byte_of_sig has, hai]
        have hNb := beAt2_lt message.data (a + (1 + sdOf key))
        by_cases hfit : a + 3 + beAt message.data (a + (1 + sdOf key)) 2 ≤ signature.size
        · have hN : beAt message.data (a + (1 + sdOf key)) 2 = beAt signature (a + 1) 2 := by
            rw [hdata, length_of_sig (by omega)]
          rw [hN] at hfit hNb
          have hcheck : MemberCheck bound runChild check Rel message key signature hash t c dg
              (· = beAt key m 2) := by
            by_cases h20 : beAt key m 2 = 20
            · exact haddr.mono fun _ hl => hl.trans h20
            · exact hlong.mono fun _ hl => by omega
          refine Safe.of_any (any_known (cost := 1300) fun _ hg => to_verifies hfork hb hLk
            (by omega) hLb hE hst has hN hNb hfit hg) (fun e hv => ?_) hK972
          refine hcheck i s a m _ _ size facts st sub rd _ e hM hR hb rfl rfl hLk
            (fun h20 h0 => h2 ⟨h20, h0⟩) hst has hai rfl hfit hv
            (fun e h => ⟨h.2.2.2, .inl h.2.2.1⟩) ?_
          intro size' facts' st' sub' rd' next hM' hR' hck hnext
          rw [walk_take h0 h1 h2 hst has hai hfit hck]
          have hb' : HeadBounds (i + 1) (s + 1) (a + 3 + beAt signature (a + 1) 2)
              (m + 2 + beAt key m 2) c t signature.size (sdOf key) key.size dg :=
            ⟨hb.keyLen, hb.sigLen, hb.sd, by omega, by omega, by have := hb.count; omega,
              by have := hb.threshold; omega, hb.count, hb.threshold, hb.digest⟩
          exact ih (i + 1) _ _ (s + 1) (by omega) (by omega) hLk hfit (by omega) hb'
            size' facts' st' sub' rd' next hM' hR' hnext
        · exact Safe.of_any (entry_refuses_shape hfork hM hb hE hst has rfl hNb (by omega))
            (fun e he => ends_of_refusal hR he) hK972
      · have heb := div248_lt message.data (a + sdOf key)
        have hskip : ¬(s < t ∧ a < signature.size ∧
            beAt message.data (a + sdOf key) 32 / 2 ^ 248 = i) := by
          rintro ⟨hst, has, he⟩
          rw [hdata, byte_of_sig has] at he
          exact hC ⟨hst, has, he⟩
        refine Safe.of_any (any_known (cost := 600) fun _ hg => skip_member hfork hb rfl heb
          hskip hg) (fun e he => ?_) hK972
        rw [walk_skip h0 h1 h2 hC]
        exact ih (i + 1) _ a s (by omega) (by omega) hLk ha hs
          ⟨hb.keyLen, hb.sigLen, hb.sd, by omega, hb.entry, by have := hb.count; omega,
            hb.signed, hb.count, hb.threshold, hb.digest⟩
          size facts st sub rd e hM.succ hR he
    by_cases h20 : beAt key m 2 = 20
    · have hA0 : beAt key (m + 2) 20 ≠ 0 := fun h => h2 ⟨h20, h⟩
      refine Safe.of_any (any_known (cost := 1500) fun _ hg => to_member_address hfork hb hic
        (by rw [e2, h20]) e20 (beAt20_lt _ _) (by omega) hA0 hg)
        (fun e he => after e (by rw [h20]; exact he)) hK
    · exact Safe.of_any (any_known (cost := 1200) fun _ hg => to_member_long hfork hb hic e2 hLb
        hLk (by omega) hg) after hK

end CompositeKeyVerifier
