import CompositeKeyVerifier.Proofs.Loop
import BytecodeLogic.Calldata
import BytecodeLogic.ByteStrings

/-!
# The loop of `_verify` once the signature is read

From the head of the loop, when no entry of the signature is left to read, `verify` returns the
word of acceptance exactly when `threshold` members have signed, the signature has no more bytes,
and the members still to read parse (`parseMembers`). No message is sent.
-/

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

namespace CompositeKeyVerifier

open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

theorem beAt20_lt (b : ByteArray) (i : Nat) : beAt b i 20 < 2 ^ 160 := by
  have := beAt_lt b i 20
  simpa using this

/-- The members still to read do not parse when the first of them does not. -/
theorem parseMembers_none {key : ByteArray} {n m : Nat}
    (h : key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20 ∨
      (beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0)) :
    parseMembers key (n + 1) m = none := by
  simp only [parseMembers]
  by_cases h1 : key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20
  · simp only [h1, ↓reduceIte]
  · have h2 : beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0 := by omega
    simp only [h2, ↓reduceIte, and_self, ite_self]

/-- The members still to read parse when the first does and the rest do. -/
theorem parseMembers_isSome {key : ByteArray} {n m : Nat}
    (h1 : m + 2 + beAt key m 2 ≤ key.size) (h2 : 20 ≤ beAt key m 2)
    (h3 : beAt key m 2 = 20 → beAt key (m + 2) 20 ≠ 0) :
    (parseMembers key (n + 1) m).isSome = (parseMembers key n (m + 2 + beAt key m 2)).isSome := by
  simp only [parseMembers]
  have h4 : ¬(key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20) := by omega
  have h5 : ¬(beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0) := fun h => h3 h.1 h.2
  simp only [h4, h5, ↓reduceIte]
  cases parseMembers key n (m + 2 + beAt key m 2) <;> rfl

/-- From the head of the loop with no entry left, the rest of the loop and the return. -/
theorem tail (hfork : .shapella ≤ fork) {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    {s a c t sigLen sd dg : Nat} (hsa : sigLen ≤ a) :
    ∀ n i m gas, c - i = n → i ≤ c → m ≤ key.size →
    HeadBounds i s a m c t sigLen sd key.size dg → 1500 * (n + 1) ≤ gas →
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash key.size)
        512 [(64, wordBytes 482#256)] gas state substate .empty)
      (Returned state substate (decide (s = t ∧ a = sigLen ∧ (parseMembers key n m).isSome))) := by
  intro n
  induction n with
  | zero =>
    intro i m gas hn hi _ hb hg
    refine Triple.consequence (exit hb (by omega) (by omega)) (fun _ h => h) fun evm h => ?_
    simpa [parseMembers] using h
  | succ n ih =>
    intro i m gas hn hi hm hb hg
    have hic : i < c := by omega
    have hL := beAt2_lt message.data (m + 132)
    have hA := beAt20_lt message.data (m + 134)
    -- A member that does not parse: the code and `parseMembers` refuse it.
    have refuse : (key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20 ∨
        (beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0)) →
        HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash key.size)
          512 [(64, wordBytes 482#256)] gas state substate .empty)
        (Returned state substate
          (decide (s = t ∧ a = sigLen ∧ (parseMembers key (n + 1) m).isSome))) := by
      intro hbad
      rw [parseMembers_none hbad]
      simp only [Option.isSome_none, Bool.false_eq_true, and_false, decide_false]
      refine member_refuses hfork hb hic rfl hL rfl hA ?_ (by omega)
      by_cases h2 : key.size < m + 2
      · exact Or.inl h2
      have e2 : beAt message.data (m + 132) 2 = beAt key m 2 := by
        rw [hdata, Nat.add_comm, beAt_key key hash signature (by omega)]
      rw [e2]
      rcases hbad with h | h | ⟨h, h'⟩
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr (Or.inl h))
      · by_cases hs : key.size < m + 2 + beAt key m 2
        · exact Or.inr (Or.inl hs)
        have e20 : beAt message.data (m + 134) 20 = beAt key (m + 2) 20 := by
          rw [hdata, show m + 134 = 132 + (m + 2) by omega,
            beAt_key key hash signature (by omega)]
        rw [e20]
        exact Or.inr (Or.inr (Or.inr ⟨h, h'⟩))
    by_cases hbad : key.size < m + 2 + beAt key m 2 ∨ beAt key m 2 < 20 ∨
        (beAt key m 2 = 20 ∧ beAt key (m + 2) 20 = 0)
    · exact refuse hbad
    have h1 : m + 2 + beAt key m 2 ≤ key.size := by omega
    have h2 : 20 ≤ beAt key m 2 := by omega
    have h3 : beAt key m 2 = 20 → beAt key (m + 2) 20 ≠ 0 := fun h h' => hbad (by omega)
    have e2 : beAt message.data (m + 132) 2 = beAt key m 2 := by
      rw [hdata, Nat.add_comm, beAt_key key hash signature (by omega)]
    have hb' : HeadBounds (i + 1) s a (m + 2 + beAt key m 2) c t sigLen sd key.size dg :=
      { hb with index := by have := hb.count; omega, member := by have := hb.keyLen; omega }
    rw [parseMembers_isSome h1 h2 h3]
    have next := ih (i + 1) (m + 2 + beAt key m 2)
    by_cases h20 : beAt key m 2 = 20
    · have e20 : beAt message.data (m + 134) 20 = beAt key (m + 2) 20 := by
        rw [hdata, show m + 134 = 132 + (m + 2) by omega,
          beAt_key key hash signature (by omega)]
      refine Triple.seq (address_skipped (next := m + 2 + beAt key m 2) hfork hb hic
        (by rw [e2, h20]) e20 (beAt20_lt _ _) (by omega) (h3 h20) hsa (by rw [h20])
        (by omega)) ?_
      unfold Skipped
      refine Triple.exists_pre fun g => Triple.pure_pre fun hg' => ?_
      exact next g (by omega) (by omega) h1 hb' (by omega)
    · refine Triple.seq (long_skipped hfork hb hic e2 (beAt2_lt _ _) h1 (by omega) hsa rfl
        (by omega)) ?_
      unfold Skipped
      refine Triple.exists_pre fun g => Triple.pure_pre fun hg' => ?_
      exact next g (by omega) (by omega) h1 hb' (by omega)

end CompositeKeyVerifier
