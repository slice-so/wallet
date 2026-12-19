import CompositeKeyVerifier.Proofs.ExactAllCheck

/-!
# The loop of `_verify` over members of both kinds, with enough gas

`loop_all`: from the head of the loop at the member of index `i`, with `n` members left, each
verifier settling with `need` gas on each call data that the code can send it (`VerifiersSettle`),
and gas for `n` members
and the reserve that `verifyGasWith` describes, the run returns what `walk` returns with the check
that `signs` gives with `verifierAnswers`, and leaves a state that reads as the one it started
from. The runner may fail only on the messages of `ToMember`.

The free memory pointer `p` and the size of memory move only with the check of a longer member;
the invariant bounds them from the bytes of the key and of the signature read so far, below
`memoryTop`, and the gas pays for the growth of memory from the price of `memoryTop` bytes: the
budget is `n * (23400 + need)`, the reserve and the price of `memoryTop` bytes, less the price of
the memory already grown.
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- `seq_known` under any assumption on the runner and any set of messages. -/
theorem seq_known_on {callee : Evm fork Nat → Message fork → Evm fork Nat → Prop}
    {S : Evm fork Nat → Message fork → Prop} {pc pc' : Nat} {stack stack' : List U256}
    {size : Nat} {facts : List (Nat × ByteArray)} {st : TransactionState} {sub : Substate}
    {rd : ByteArray} {gas cost : Nat} {Q : Evm fork Nat → Prop}
    (h : HoareGA fork (Known CODE message pc stack size facts gas st sub rd)
      (fun e => ∃ g, gas ≤ g + cost ∧ Known CODE message pc' stack' size facts g st sub rd e))
    (next : ∀ g, g ≤ gas → gas ≤ g + cost → HoareOn fork callee S
      (Known CODE message pc' stack' size facts g st sub rd) Q) :
    HoareOn fork callee S (Known CODE message pc stack size facts gas st sub rd) Q := by
  refine HoareOn.seq (Q := fun e => ∃ g, g ≤ gas ∧ gas ≤ g + cost ∧
    Known CODE message pc' stack' size facts g st sub rd e) (HoareOn.of_hoare ?_) ?_
  · intro evm hk
    obtain ⟨after, hr, g, hg, hk'⟩ := h.toG.toHoare evm hk
    have hle : after.gas ≤ evm.gas := hr.gasHeld_le Step.gasHeld_le
    have e1 : evm.gas = gas := hk.1.2.2.2.2.2.2.1
    have e2 : after.gas = g := hk'.1.2.2.2.2.2.2.1
    exact ⟨after, hr, g, by omega, hg, hk'⟩
  · intro bound runChild meets e ⟨g, hle, hge, hk⟩ within
    exact next g hle hge bound runChild meets e hk within

/-- `done_of` under any assumption on the runner and any set of messages. -/
theorem done_on {callee : Evm fork Nat → Message fork → Evm fork Nat → Prop}
    {S : Evm fork Nat → Message fork → Prop} {P : Evm fork Nat → Prop}
    {st state : TransactionState} {sub : Substate} {b : Bool} (hr : ReadsAs st state)
    (h : HoareGA fork P (Returned st sub b)) : HoareOn fork callee S P (Done state b) :=
  HoareOn.of_hoare (Triple.consequence h.toG.toHoare (fun _ h => h) fun _ he => ⟨st, sub, hr, he⟩)

/-- A member whose entry is next and fits, and that does not sign, ends the walk. -/
theorem walk_refuse {check : ByteArray → ByteArray → Bool} {key signature : ByteArray}
    {t n i m a s : Nat} (h0 : ¬key.size < m + 2)
    (h1 : ¬(key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20))
    (h2 : ¬(beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0))
    (hst : s < t) (has : a < signature.size) (hai : (byteAtOrZero signature a).toNat = i)
    (hfit : a + 3 + beAt signature (a + 1) 2 ≤ signature.size)
    (hck : check (slice key (m + 2) (m + 2 + beAt key m 2))
      (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) = false) :
    walk check key signature t (n + 1) i m a s = false := by
  have h3 : ¬signature.size < a + 3 := by omega
  have h4 : ¬signature.size < a + 3 + beAt signature (a + 1) 2 := by omega
  simp only [walk, h0, h1, h2, hst, has, hai, h3, h4, hck, and_self, ↓reduceIte,
    Bool.false_eq_true]

/-- The bounds on the free memory pointer at the next member, after a check that moved it from
`p` to `q`. -/
theorem next_pointer {p q i m a L N : Nat} (hp1 : p ≤ 482 + 240 * i + m + a)
    (hp2 : p ≤ 482 + 262144 * i) (hq : q ≤ p + 238 + L + N) (hL : L < 2 ^ 16) (hN : N < 2 ^ 16) :
    q ≤ 482 + 240 * (i + 1) + (m + 2 + L) + (a + 3 + N) ∧ q ≤ 482 + 262144 * (i + 1) := by
  omega

/-- The budget at the next member, after the head, the entry and the check of a member spent at
most `1500`, `1300` and `20590 + need` gas besides the growth of memory. -/
theorem next_budget {n need R T gas g1 g2 g3 size size' : Nat}
    (hg : n * (23400 + need) + (23400 + need) + R + T ≤ gas + size) (h1 : gas ≤ g1 + 1500)
    (h2 : g1 ≤ g2 + 1300) (h3 : g2 + size ≤ g3 + 20590 + need + size') :
    n * (23400 + need) + R + T ≤ g3 + size' := by
  omega

/-- From the head of the loop at the member of index `i`, at byte `m = memberOffset key i` of the
key, with `n` members left, the entry at byte `a` of the signature, `s` members signed, the free
memory pointer `p` and memory of `size` bytes, bounded from the bytes read so far, a state that
reads as `state`, and gas for `n` members, the reserve and the price of `memoryTop` bytes less
that of `size` bytes: the run returns what `walk` returns with the check that `signs` gives, with
`verifierAnswers`, and a state that reads as `state`. -/
theorem loop_all (hfork : .shapella ≤ fork) {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT) {state : TransactionState}
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    {need c t dg : Nat} (hc : (byteAtOrZero key 1).toNat = c)
    (hdg : digest message.currentTarget.toU256.toNat hash = dg)
    (hsettle : VerifiersSettle message state key hash signature need) :
    ∀ n i m a s p size, c - i = n → i ≤ c → s ≤ t → memberOffset key i = m →
    HeadBounds i s a m c t signature.size (sdOf key) key.size dg →
    m ≤ key.size → a ≤ signature.size →
    482 ≤ p → p ≤ 482 + 240 * i + m + a → p ≤ 482 + 262144 * i → 512 ≤ size → size ≤ p + 64 →
    ∀ gas st sub rd, ReadsAs st state →
    n * (23400 + need) + (need / 63 + 1 + 64 * (600 + memoryGasCost (memoryTop key signature))) +
      memoryGasCost (memoryTop key signature) ≤ gas + memoryGasCost size →
    gas < 2 ^ 256 →
    HoareOn fork RunsBoth (ToMember message state need)
      (Known CODE message 688
        (headStack i s a m dg c t signature.size (sdOf key) hash key.size) size
        [(64, wordBytes (w p))] gas st sub rd)
      (Done state (walk (fun member entry => signs (verifierAnswers message state) member dg entry)
        key signature t n i m a s)) := by
  have htop : memoryTop key signature = 546 + 240 * c + key.size + signature.size := by
    unfold memoryTop; rw [hc]
  generalize memoryTop key signature = top at htop ⊢
  intro n
  induction n with
  | zero =>
    intro i m a s p size hn hi hs hm hb hmk ha hp0 hp1 hp2 hsz0 hsz1 gas st sub rd hr hg hgw
    have hib := hb.index
    have hgr := growth_le (size := size) (e := p + 32) (top := top)
      (memSize_le (by omega) (by omega))
    exact done_on hr (exit_ptr hb (by omega) hp0 (by omega) (by omega))
  | succ n ih =>
    intro i m a s p size hn hi hs hm hb hmk ha hp0 hp1 hp2 hsz0 hsz1 gas st sub rd hr hg hgw
    rw [Nat.succ_mul] at hg
    have hic : i < c := by omega
    have hcb := hb.count
    have hib := hb.index
    have hgr := growth_le (size := size) (e := p + 32) (top := top)
      (memSize_le (by omega) (by omega))
    have hLb := beAt2_lt key m
    -- The key ends inside the member's length.
    by_cases h0 : key.size < m + 2
    · rw [show walk _ key signature t (n + 1) i m a s = false by simp [walk, h0]]
      exact done_on hr (member_refuses_ptr hfork hb hic rfl (beAt2_lt _ _) rfl
        (CompositeKeyVerifier.beAt20_lt _ _) (.inl h0) hp0 (by omega) (by omega))
    have e2 : beAt message.data (m + 132) 2 = beAt key m 2 := by
      rw [hdata, Nat.add_comm, beAt_key key hash signature (by omega)]
    -- The key ends inside the member, or the member is shorter than an address.
    by_cases h1 : key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20
    · rw [show walk _ key signature t (n + 1) i m a s = false by
        simp only [walk, h0, h1, ↓reduceIte]]
      exact done_on hr (member_refuses_ptr hfork hb hic e2 hLb rfl
        (CompositeKeyVerifier.beAt20_lt _ _) (h1.elim (fun h => .inr (.inl h))
          fun h => .inr (.inr (.inl h))) hp0 (by omega) (by omega))
    have e20 : beAt message.data (m + 134) 20 = beAt key (m + 2) 20 := by
      rw [hdata, show m + 134 = 132 + (m + 2) by omega, beAt_key key hash signature (by omega)]
    -- The member is the zero address.
    by_cases h2 : beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0
    · rw [show walk _ key signature t (n + 1) i m a s = false by
        simp [walk, h0, h2]]
      exact done_on hr (member_refuses_ptr hfork hb hic e2 hLb e20
        (CompositeKeyVerifier.beAt20_lt _ _) (.inr (.inr (.inr h2))) hp0 (by omega) (by omega))
    have hkL : m + 2 + beAt key m 2 ≤ key.size := by omega
    have hmb : m + 2 + beAt key m 2 < 2 ^ 62 := by have := hb.keyLen; omega
    have hm1 : memberOffset key (i + 1) = m + 2 + beAt key m 2 := by rw [← hm]; rfl
    -- The member parses: on to `0x3cc`.
    have hto : HoareGA fork (Known CODE message 688
        (headStack i s a m dg c t signature.size (sdOf key) hash key.size) size
        [(64, wordBytes (w p))] gas st sub rd)
        (fun e => ∃ g, gas ≤ g + 1500 ∧ Known CODE message 972
          (memberStack (m + 2 + beAt key m 2) i s a m dg c t signature.size (sdOf key) hash
            key.size) size [(64, wordBytes (w p))] g st sub rd e) := by
      by_cases hL20 : beAt key m 2 = 20
      · rw [hL20]
        exact to_member_address hfork hb hic (e2.trans hL20) e20
          (CompositeKeyVerifier.beAt20_lt _ _) (by omega) (fun h => h2 ⟨hL20, h⟩) (by omega)
      · exact Triple.consequence (to_member_long hfork hb hic e2 hLb (by omega) (by omega)
          (by omega)) (fun _ h => h) fun _ ⟨g, hg, hk⟩ => ⟨g, by omega, hk⟩
    refine seq_known_on hto fun g1 hg1 hg1' => ?_
    by_cases hC : s < t ∧ a < signature.size ∧ (byteAtOrZero signature a).toNat = i
    · obtain ⟨hst, has, hai⟩ := hC
      have hE : beAt message.data (a + sdOf key) 32 / 2 ^ 248 = i := by
        rw [hdata, byte_of_sig has, hai]
      have hNb := beAt2_lt message.data (a + (1 + sdOf key))
      by_cases hfit : a + 3 + beAt message.data (a + (1 + sdOf key)) 2 ≤ signature.size
      · have hN : beAt message.data (a + (1 + sdOf key)) 2 = beAt signature (a + 1) 2 := by
          rw [hdata, length_of_sig (by omega)]
        rw [hN] at hfit hNb
        -- The entry is the member's: on to `_verifies`, then the check of the member.
        refine seq_known_on (to_verifies (L := beAt key m 2) hfork hb hkL (by omega) hLb hE hst
          has hN hNb hfit (by omega)) fun g2 hg2 hg2' => ?_
        have hcheck : HoareOn fork RunsBoth (ToMember message state need)
            (Known CODE message 1307 (verifiesStack (beAt signature (a + 1) 2) (beAt key m 2) i s
              a m dg c t signature.size (sdOf key) hash key.size) size [(64, wordBytes (w p))] g2
              st sub rd)
            (CheckEnd (message := message) state
              (signs (verifierAnswers message state) (slice key (m + 2) (m + 2 + beAt key m 2)) dg
                (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2))) g2 need p size
              (beAt key m 2) (beAt signature (a + 1) 2)
              (headStack (i + 1) (s + 1) (a + 3 + beAt signature (a + 1) 2) (m + 2 + beAt key m 2)
                dg c t signature.size (sdOf key) hash key.size)) := by
          by_cases hL20 : beAt key m 2 = 20
          · rw [hL20]
            exact check_address (top := top) hfork hdata hpre hcode1 hdepth hb (by omega)
              (fun h => h2 ⟨hL20, h⟩) hNb hfit hr hp0 (by omega) hsz0 hsz1 (by omega)
              (by omega) (by omega)
          · have hv := hsettle i (by omega) (by rw [hm]; omega) a hai hfit
            rw [keyMember, hm, Recover.size_slice hkL, BytecodeLogic.beAt_slice (by omega),
              Nat.add_zero, Nat.add_sub_cancel_left, hdg] at hv
            exact check_long (top := top) hfork hdata hdepth hb (by omega) hLb hkL hNb hfit hv hr hp0
              (by omega) hsz1 (by omega) (by omega) (by omega)
        refine HoareOn.seq hcheck ?_
        intro bound runChild meets e he within
        rcases he with ⟨htrue, g3, q, size', st', sub', rd', hr', hg3, hg3', hq0, hq1, hs0, hs1,
          hk⟩ | ⟨hfalse, hdone⟩
        · -- The member signs: on to the next member.
          have h1' : ¬(key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20) := h1
          rw [walk_take h0 h1' h2 hst has hai hfit htrue]
          have hb' : HeadBounds (i + 1) (s + 1) (a + 3 + beAt signature (a + 1) 2)
              (m + 2 + beAt key m 2) c t signature.size (sdOf key) key.size dg :=
            ⟨hb.keyLen, hb.sigLen, hb.sd, hmb, by have := hb.sigLen; omega, by omega,
              by have := hb.threshold; omega, hb.count, hb.threshold, hb.digest⟩
          obtain ⟨hq1', hq2'⟩ := next_pointer hp1 hp2 hq1 hLb hNb
          have hbud := next_budget hg hg1' hg2' (by omega)
          exact ih (i + 1) _ _ (s + 1) q size' (by omega) (by omega) (by omega) hm1 hb' hkL
            hfit (by omega) hq1' hq2' (by omega) hs1 g3 st' sub' rd' hr' hbud (by omega)
            bound runChild meets e hk within
        · -- The member does not sign: `verify` refuses.
          rw [walk_refuse h0 h1 h2 hst has hai hfit hfalse]
          exact ⟨e, .refl e, .inl hdone⟩
      · -- The entry runs past the end of the signature: `verify` refuses.
        rw [show walk _ key signature t (n + 1) i m a s = false by
          by_cases h3 : signature.size < a + 3
          · simp only [walk, h0, h1, h2, hst, has, hai, and_self, ↓reduceIte, h3]
          · have hN : beAt message.data (a + (1 + sdOf key)) 2 = beAt signature (a + 1) 2 := by
              rw [hdata, length_of_sig (by omega)]
            rw [hN] at hfit
            simp only [walk, h0, h1, h2, hst, has, hai, and_self, ↓reduceIte, h3,
              show signature.size < a + 3 + beAt signature (a + 1) 2 by omega]]
        exact done_on hr (entry_refuses_ptr hfork hb hE hst has rfl hNb (by omega) hp0
          (by omega) (by omega))
    · -- The member has no entry: it is passed over.
      have heb := div248_lt message.data (a + sdOf key)
      have hskip : ¬(s < t ∧ a < signature.size ∧
          beAt message.data (a + sdOf key) 32 / 2 ^ 248 = i) := by
        rintro ⟨hst, has, he⟩
        rw [hdata, byte_of_sig has] at he
        exact hC ⟨hst, has, he⟩
      rw [walk_skip h0 h1 h2 hC]
      refine seq_known_on (skip_member hfork hb rfl heb hskip (by omega)) fun g hgl hgl' => ?_
      exact ih (i + 1) _ a s p size (by omega) (by omega) hs hm1
        ⟨hb.keyLen, hb.sigLen, hb.sd, hmb, hb.entry, by omega, hb.signed, hb.count, hb.threshold,
          hb.digest⟩ hkL ha hp0 (by omega) (by omega) hsz0 hsz1 g st sub rd hr (by omega)
        (by omega)

end CompositeKeyVerifier.Exact
