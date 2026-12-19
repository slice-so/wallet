import CompositeKeyVerifier.Proofs.Digest
import BytecodeLogic.Reads

/-!
# Iterations of the loop of `_verify` that send no message

From the head of the loop (`0x2b0`), with the free memory pointer at `0x1e2` where the digest left
it: the exit, when every member has been read, returns whether the signature had exactly
`threshold` entries, all read; a member that does not parse makes `verify` return the word of
refusal; a member with no entry left is passed over.
-/

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

namespace CompositeKeyVerifier

open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/-- The frame stopped with no error, returning the word of `b`, with the state and substate it
started from. -/
def Returned (state : State.TransactionState) (substate : Substate) (b : Bool)
    (evm : Evm fork Nat) : Prop :=
  evm.running = false ∧ evm.error = none ∧ evm.output = resultWord b ∧ evm.state = state ∧
    evm.substate = substate

/-- The RETURN of the word of refusal that `verify` wrote at `0x1e2`. -/
theorem return_refusal {gas : Nat} :
    HoareGA fork (Known CODE message 116 [482#256, 32#256, w 38458136] 544
        [(482, wordBytes
          115792089210356248756420345214020892766250353992003419616917011526809519390720#256),
          (64, wordBytes 482#256)] gas state substate .empty)
      (Returned state substate false) := by
  refine Triple.consequence (return_knownGA (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_fact) (by evm_size)) (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

/-- The RETURN of the word of acceptance that `verify` wrote at `0x1e2`. -/
theorem return_acceptance {gas : Nat} :
    HoareGA fork (Known CODE message 116 [482#256, 32#256, w 38458136] 544
        [(482, wordBytes
          1036829295478026037710316140930652791116508914853706801996140073055342821376#256),
          (64, wordBytes 482#256)] gas state substate .empty)
      (Returned state substate true) := by
  refine Triple.consequence (return_knownGA (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_fact) (by evm_size)) (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  refine ⟨h1, h2, ?_, h5, h6⟩
  rw [h3, wordBytes_w (by decide)]
  rfl

/-- Bounds on the numbers at the head of the loop. -/
structure HeadBounds (i s a m c t sigLen sd keyLen dg : Nat) : Prop where
  keyLen : keyLen < 2 ^ 62
  sigLen : sigLen < 2 ^ 62
  sd : sd < 2 ^ 62
  member : m < 2 ^ 62
  entry : a < 2 ^ 62
  index : i < 256
  signed : s < 256
  count : c < 256
  threshold : t < 256
  digest : dg < 2 ^ 256

/- Each path is up to 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- Once every member has been read, `verify` returns whether `threshold` members signed and the
signature has no more bytes. -/
theorem exit {gas i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : c ≤ i) (hg : 400 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        512 [(64, wordBytes 482#256)] gas state substate .empty)
      (Returned state substate (decide (s = t ∧ a = sigLen))) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hi' : ¬i < c := by omega
  unfold headStack
  gstep
  by_cases hst : s = t
  · by_cases has : a = sigLen
    · ggo [hi', hst, has]
      simpa [hst, has] using return_acceptance
    · ggo [hi', hst, has]
      simpa [hst, has] using return_refusal
  · ggo [hi', hst]
    simpa [hst] using return_refusal

/- Each path is up to 80 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- A member that does not parse makes `verify` return the word of refusal: the key ends inside
its length or its bytes, it is shorter than an address, or it is the zero address. -/
theorem member_refuses (hfork : .shapella ≤ fork) {gas i s a m c t sigLen sd hash keyLen dg L A : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (hA : beAt message.data (m + 134) 20 = A) (hAb : A < 2 ^ 160)
    (hbad : keyLen < m + 2 ∨ keyLen < m + 2 + L ∨ L < 20 ∨ (L = 20 ∧ A = 0))
    (hg : 1500 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        512 [(64, wordBytes 482#256)] gas state substate .empty)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold headStack
  gstep
  by_cases h1 : keyLen < m + 2
  · ggo [h1, hi]
    exact return_refusal
  have h2 : m + 2 ≤ keyLen := by omega
  by_cases h3 : keyLen < m + 2 + L
  · ggo [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3]
    exact return_refusal
  by_cases h4 : L < 20
  · ggo [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3, h4]
    exact return_refusal
  have h5 : L = 20 ∧ A = 0 := by omega
  obtain ⟨rfl, rfl⟩ := h5
  ggo [h1, hi, beAt_mask2, beAt_mask20, mask20_high hAb, Nat.mul_div_cancel, hL, h3, h4, hA]
  exact return_refusal

/-- What a member passed over leaves: the head of the loop at the next member, with at most 1500
gas less. -/
def Skipped (gas i s a next dg c t sigLen sd hash keyLen size : Nat)
    (facts : List (Nat × ByteArray)) (state : State.TransactionState) (substate : Substate)
    (evm : Evm fork Nat) : Prop :=
  ∃ g, gas ≤ g + 1500 ∧ Known CODE message 688
    (headStack (i + 1) s a next dg c t sigLen sd hash keyLen) size facts g state substate .empty evm

/- Two paths of about 80 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `member_skipped` for an address. -/
theorem address_skipped (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg A next : Nat}
    {size : Nat} {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = 20)
    (hA : beAt message.data (m + 134) 20 = A) (hAb : A < 2 ^ 160)
    (hk : m + 2 + 20 ≤ keyLen) (hA0 : A ≠ 0)
    (hsa : sigLen ≤ a) (hnext : m + 2 + 20 = next) (hg : 1500 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size facts gas state substate .empty)
      (Skipped (message := message) gas i s a next dg c t sigLen sd hash keyLen size facts state
        substate) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have h1 : ¬keyLen < m + 2 := by omega
  have h3 : ¬keyLen < m + 2 + 20 := by omega
  unfold headStack Skipped
  gstep
  by_cases hst : s < t
  all_goals
    ggountil 688 [h1, hi, beAt_mask2, beAt_mask20, mask20_high hAb, Nat.mul_div_cancel, hL,
      h3, hA, hA0, hst, hsa]
    rw [one_add_w]
    refine Triple.of_imp fun evm h => ?_
    rw [show 20 + (m + 2) = next by omega] at h
    exact ⟨_, by omega, h⟩

/- Two paths of about 80 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- `member_skipped` for a verifier and its key. -/
theorem long_skipped (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg L next : Nat}
    {size : Nat} {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (hk : m + 2 + L ≤ keyLen) (h20 : 20 < L)
    (hsa : sigLen ≤ a) (hnext : m + 2 + L = next) (hg : 1500 ≤ gas) :
    HoareGA fork (Known CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen)
        size facts gas state substate .empty)
      (Skipped (message := message) gas i s a next dg c t sigLen sd hash keyLen size facts state
        substate) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have h1 : ¬keyLen < m + 2 := by omega
  have h3 : ¬keyLen < m + 2 + L := by omega
  have h4 : ¬L < 20 := by omega
  have hl : L ≠ 20 := by omega
  unfold headStack Skipped
  gstep
  by_cases hst : s < t
  all_goals
    ggountil 688 [h1, hi, beAt_mask2, Nat.mul_div_cancel, hL, h3, h4, hl, hst, hsa]
    rw [one_add_w]
    refine Triple.of_imp fun evm h => ?_
    rw [show L + (m + 2) = next by omega] at h
    exact ⟨_, by omega, h⟩

end CompositeKeyVerifier
