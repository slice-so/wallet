import CompositeKeyVerifier.AddressKeys
import CompositeKeyVerifier.Proofs.ExactCheck
import CompositeKeyVerifier.Proofs.Induction

/-!
# The loop of `_verify` over members that are addresses, with enough gas

`loop_exact`: from the head of the loop at the member of index `i`, when every member left is a
20-byte address, with 9500 gas per member left and 1500 more, the run returns what `walk` returns
with the check that `signs` gives, and leaves a state that reads as the one it started from. The
runner may fail only on the messages to ECRECOVER (`ToPrecompile`). Memory keeps its size, 512
bytes, and the free memory pointer `0x1e2`: the check of an address restores both, and only a
refusal grows memory, which ends the run.
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open CompositeKeyVerifier.Recover (AddressEnd ADDRESS_COST size_slice)
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- The run returned the word of `b` with no error, with a state that reads as `state`. -/
def Done (state : TransactionState) (b : Bool) (evm : Evm fork Nat) : Prop :=
  ∃ st sub, ReadsAs st state ∧ Returned st sub b evm

/-- A block that returns, from a state that reads as `state`. -/
theorem done_of {P : Evm fork Nat → Prop} {st state : TransactionState} {sub : Substate}
    {b : Bool} (hr : ReadsAs st state) (h : HoareGA fork P (Returned st sub b)) :
    HoareOn fork RunsPrecompile ToPrecompile P (Done state b) :=
  HoareOn.of_hoare (Triple.consequence h.toG.toHoare (fun _ h => h) fun _ he => ⟨st, sub, hr, he⟩)

/-- A block between known frames that spends at most `cost` gas, then a run from its end: the gas
`g` left after the block is at most the gas before it, since no step adds gas. -/
theorem seq_known {pc pc' : Nat} {stack stack' : List U256} {size : Nat}
    {facts : List (Nat × ByteArray)} {st : TransactionState} {sub : Substate} {rd : ByteArray}
    {gas cost : Nat} {Q : Evm fork Nat → Prop}
    (h : HoareGA fork (Known CODE message pc stack size facts gas st sub rd)
      (fun e => ∃ g, gas ≤ g + cost ∧ Known CODE message pc' stack' size facts g st sub rd e))
    (next : ∀ g, g ≤ gas → gas ≤ g + cost → HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message pc' stack' size facts g st sub rd) Q) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message pc stack size facts gas st sub rd) Q := by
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

/-- The bytes of the call data that the code reads as an entry's signature are those of the
signature. -/
theorem slice_sig {key signature : ByteArray} {hash p N : Nat} (h : p + N ≤ signature.size) :
    slice (verifyCalldata key hash signature) (p + sdOf key) (p + sdOf key + N) =
      slice signature p (p + N) := by
  have hsz := size_verifyCalldata key hash signature
  have hpad := le_padded signature.size
  have hsd : sdOf key = 4 + sigOffset key + 32 := by unfold sdOf sigOffset; omega
  apply EthLib.Base.eq_of_byteAtOrZero
    (by rw [size_slice (by omega), size_slice h]; omega)
  intro j
  rw [slice, slice, EthLib.Base.byteAtOrZero_extract, EthLib.Base.byteAtOrZero_extract]
  by_cases hj : j < N
  · simp only [show p + sdOf key + j < min (p + sdOf key + N)
      (verifyCalldata key hash signature).size by omega,
      show p + j < min (p + N) signature.size by omega, ite_true]
    rw [hsd, show p + (4 + sigOffset key + 32) + j = 4 + sigOffset key + 32 + (p + j) by omega,
      byte_sig key hash signature (by omega)]
  · simp only [show ¬ p + sdOf key + j < min (p + sdOf key + N)
      (verifyCalldata key hash signature).size by omega,
      show ¬ p + j < min (p + N) signature.size by omega, ite_false]

/-- A 20-byte member signs exactly with a signature from which `recovered` gives its address. -/
theorem signs_address {answers : Nat → ByteArray → Bool} {key sig : ByteArray} {m dg : Nat}
    (hm : m + 2 + 20 ≤ key.size) :
    signs answers (slice key (m + 2) (m + 2 + 20)) dg sig =
      decide (recovered dg sig % 2 ^ 160 = beAt key (m + 2) 20) := by
  have hs : (slice key (m + 2) (m + 2 + 20)).size = 20 := by rw [size_slice hm]; omega
  simp only [signs, hs, ite_true, beAt_slice (show m + 2 + 0 + 20 ≤ m + 2 + 20 by omega),
    Nat.add_zero]

theorem growth_refusal : growth 512 (482 + 32) ≤ 100 := by decide

/-- The gas left after a member that signed. -/
theorem gas_take {n gas g1 g2 g3 : Nat} (hg : 9500 * (n + 1) + 1500 ≤ gas)
    (h1 : gas ≤ g1 + 1500) (h2 : g1 ≤ g2 + 1300) (h3 : g2 ≤ g3 + ADDRESS_COST) :
    9500 * n + 1500 ≤ g3 := by
  unfold ADDRESS_COST at h3; omega

/-- From the head of the loop at the member of index `i` (at byte `2 + 22 * i` of the key), with
`n` members left, all of them addresses, the entry at byte `a` of the signature, `s` members
signed, a state that reads as `state` and `9500 * n + 1500` gas at least: the run returns what
`walk` returns with the check that `signs` gives, with a state that reads as `state`. -/
theorem loop_exact (hfork : .shapella ≤ fork) {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT) {state : TransactionState}
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (answers : Nat → ByteArray → Bool) {c t dg : Nat}
    (haddr : ∀ j < c, beAt key (2 + 22 * j) 2 = 20) :
    ∀ n i a s, c - i = n → i ≤ c → s ≤ t →
    HeadBounds i s a (2 + 22 * i) c t signature.size (sdOf key) key.size dg →
    ∀ gas st sub rd, ReadsAs st state → 9500 * n + 1500 ≤ gas → gas < 2 ^ 256 →
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 688
        (headStack i s a (2 + 22 * i) dg c t signature.size (sdOf key) hash key.size) 512
        [(64, wordBytes 482#256)] gas st sub rd)
      (Done state (walk (fun member entry => signs answers member dg entry) key signature t n i
        (2 + 22 * i) a s)) := by
  intro n
  induction n with
  | zero =>
    intro i a s hn hi hs hb gas st sub rd hr hg hgw
    exact done_of hr (exit_rd hb (by omega) (by omega))
  | succ n ih =>
    intro i a s hn hi hs hb gas st sub rd hr hg hgw
    have hic : i < c := by omega
    have hL20 := haddr i hic
    have hL := beAt2_lt message.data (2 + 22 * i + 132)
    have hA := CompositeKeyVerifier.beAt20_lt message.data (2 + 22 * i + 134)
    have hkb := hb.keyLen
    have hsb := hb.sigLen
    have hcb := hb.count
    have htb := hb.threshold
    have hmb : 2 + 22 * (i + 1) < 2 ^ 62 := by omega
    -- The key ends inside the member's length.
    by_cases h0 : key.size < 2 + 22 * i + 2
    · rw [show walk _ key signature t (n + 1) i (2 + 22 * i) a s = false by simp [walk, h0]]
      exact done_of hr (member_refuses_rd hfork hb hic rfl hL rfl hA (.inl h0) (by omega))
    have e2 : beAt message.data (2 + 22 * i + 132) 2 = 20 := by
      rw [hdata, Nat.add_comm, beAt_key key hash signature (by omega), hL20]
    -- The key ends inside the member.
    by_cases h1 : key.size < 2 + 22 * i + 2 + 20
    · rw [show walk _ key signature t (n + 1) i (2 + 22 * i) a s = false by
        simp [walk, h0, hL20, h1]]
      exact done_of hr (member_refuses_rd hfork hb hic e2 (by decide) rfl hA (.inr (.inl h1))
        (by omega))
    have e20 : beAt message.data (2 + 22 * i + 134) 20 = beAt key (2 + 22 * i + 2) 20 := by
      rw [hdata, show 2 + 22 * i + 134 = 132 + (2 + 22 * i + 2) by omega,
        beAt_key key hash signature (by omega)]
    -- The member is the zero address.
    by_cases h2 : beAt key (2 + 22 * i + 2) 20 = 0
    · rw [show walk _ key signature t (n + 1) i (2 + 22 * i) a s = false by
        simp [walk, h0, hL20, h1, h2]]
      exact done_of hr (member_refuses_rd hfork hb hic e2 (by decide) e20
        (CompositeKeyVerifier.beAt20_lt _ _) (.inr (.inr (.inr ⟨rfl, h2⟩))) (by omega))
    have h0' : ¬key.size < 2 + 22 * i + 2 := h0
    have h1' : ¬(key.size < 2 + 22 * i + 2 + beAt key (2 + 22 * i) 2 ∨
        beAt key (2 + 22 * i) 2 < 20) := by rw [hL20]; omega
    have h2' : ¬(beAt key (2 + 22 * i) 2 = 20 ∧ beAt key (2 + 22 * i + 2) 20 = 0) :=
      fun h => h2 h.2
    have hnext : 2 + 22 * i + 2 + 20 = 2 + 22 * (i + 1) := by omega
    -- The member parses: on to `0x3cc`.
    refine seq_known (to_member_address hfork hb hic e2 e20 (CompositeKeyVerifier.beAt20_lt _ _)
      (by omega) h2 (by omega)) fun g1 hg1 hg1' => ?_
    by_cases hC : s < t ∧ a < signature.size ∧ (byteAtOrZero signature a).toNat = i
    · obtain ⟨hst, has, hai⟩ := hC
      have hE : beAt message.data (a + sdOf key) 32 / 2 ^ 248 = i := by
        rw [hdata, byte_of_sig has, hai]
      have hNb := beAt2_lt message.data (a + (1 + sdOf key))
      by_cases hfit : a + 3 + beAt message.data (a + (1 + sdOf key)) 2 ≤ signature.size
      · have hN : beAt message.data (a + (1 + sdOf key)) 2 = beAt signature (a + 1) 2 := by
          rw [hdata, length_of_sig (by omega)]
        rw [hN] at hfit hNb
        -- The entry is the member's: on to `_verifies`, then the check of the address.
        refine seq_known (to_verifies (L := 20) hfork hb (by omega) (by decide) (by decide) hE hst
          has hN hNb hfit (by omega)) fun g2 hg2 hg2' => ?_
        have hfitd : a + 3 + sdOf key + beAt signature (a + 1) 2 ≤ message.data.size := by
          have hsz := size_verifyCalldata key hash signature
          have hpad := le_padded signature.size
          have hsd : sdOf key = 4 + sigOffset key + 32 := by unfold sdOf sigOffset; omega
          rw [hdata]; omega
        have hsig := slice_sig (key := key) (hash := hash) (p := a + 3)
          (N := beAt signature (a + 1) 2) hfit
        have hck := signs_address (answers := answers) (dg := dg)
          (sig := slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2))
          (by omega : 2 + 22 * i + 2 + 20 ≤ key.size)
        have hgr := growth_refusal
        have hcost : ADDRESS_COST = 6600 := rfl
        refine HoareOn.seq (address_on hfork hpre (codeHash_of_readsAs hr hcode1) hdepth hb
          e20 h2 hNb hfitd (p := 482) (by decide) (by decide) (by decide) (gas := g2)
          (by omega) (by omega)) ?_
        rw [hdata, hsig]
        by_cases hrec : recovered dg (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) %
            2 ^ 160 = beAt key (2 + 22 * i + 2) 20
        · -- The member signs: on to the next member.
          have hcheck : (fun member entry => signs answers member dg entry)
              (slice key (2 + 22 * i + 2) (2 + 22 * i + 2 + beAt key (2 + 22 * i) 2))
              (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) = true := by
            simp only [hL20, hck, hrec, decide_true]
          rw [walk_take h0' h1' h2' hst has hai hfit hcheck, hL20, hnext]
          have hb' : HeadBounds (i + 1) (s + 1) (a + 3 + beAt signature (a + 1) 2)
              (2 + 22 * (i + 1)) c t signature.size (sdOf key) key.size dg :=
            ⟨hb.keyLen, hb.sigLen, hb.sd, hmb, by omega, by omega, by omega, hb.count,
              hb.threshold, hb.digest⟩
          intro bound runChild meets e he within
          rcases he with ⟨-, g3, st', sub', rd', hg3, hg3', hr', hk⟩ | ⟨hne, -⟩
          · exact ih (i + 1) _ (s + 1) (by omega) (by omega) (by omega) hb' g3 st' sub' rd'
              (hr'.trans hr) (gas_take hg hg1' hg2' hg3')
              (by omega) bound runChild meets e hk within
          · exact absurd hrec hne
        · -- The member does not sign: `verify` refuses.
          have hcheck : (fun member entry => signs answers member dg entry)
              (slice key (2 + 22 * i + 2) (2 + 22 * i + 2 + beAt key (2 + 22 * i) 2))
              (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2)) = false := by
            simp only [hL20, hck, hrec, decide_false]
          rw [show walk _ key signature t (n + 1) i (2 + 22 * i) a s = false by
            simp only [walk, h0', h1', h2', hst, has, hai, and_self, ↓reduceIte,
              show ¬signature.size < a + 3 by omega, show ¬signature.size < a + 3 +
                beAt signature (a + 1) 2 by omega]
            simp only at hcheck
            simp [hcheck]]
          intro bound runChild meets e he within
          rcases he with ⟨heq, -⟩ | ⟨-, st', sub', hr', hret⟩
          · exact absurd heq hrec
          · exact ⟨e, .refl e, .inl ⟨st', sub', hr'.trans hr, hret⟩⟩
      · -- The entry runs past the end of the signature: `verify` refuses.
        rw [show walk _ key signature t (n + 1) i (2 + 22 * i) a s = false by
          by_cases h3 : signature.size < a + 3
          · simp only [walk, h0', h1', h2', hst, has, hai, and_self, ↓reduceIte, h3]
          · have hN : beAt message.data (a + (1 + sdOf key)) 2 = beAt signature (a + 1) 2 := by
              rw [hdata, length_of_sig (by omega)]
            rw [hN] at hfit
            simp only [walk, h0', h1', h2', hst, has, hai, and_self, ↓reduceIte, h3,
              show signature.size < a + 3 + beAt signature (a + 1) 2 by omega]]
        exact done_of hr (entry_refuses hfork hb hE hst has rfl hNb (by omega) (by omega))
    · -- The member has no entry: it is passed over.
      have heb := div248_lt message.data (a + sdOf key)
      have hskip : ¬(s < t ∧ a < signature.size ∧
          beAt message.data (a + sdOf key) 32 / 2 ^ 248 = i) := by
        rintro ⟨hst, has, he⟩
        rw [hdata, byte_of_sig has] at he
        exact hC ⟨hst, has, he⟩
      rw [walk_skip h0' h1' h2' hC, hL20, hnext]
      refine seq_known (skip_member hfork hb rfl heb hskip (by omega)) fun g hgl hgl' => ?_
      exact ih (i + 1) a s (by omega) (by omega) hs
        ⟨hb.keyLen, hb.sigLen, hb.sd, hmb, hb.entry, by omega, hb.signed, hb.count, hb.threshold,
          hb.digest⟩ g st sub rd hr (by omega)
        (by omega)

end CompositeKeyVerifier.Exact
