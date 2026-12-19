import CompositeKeyVerifier.Proofs.Encode
import CompositeKeyVerifier.Proofs.VerifierBlock
import CompositeKeyVerifier.Proofs.RecoverCheck

/-!
# The check of a member longer than 20 bytes, against `signs`

`long_check`: on the call data of `verify(key, hash, signature)`, from `_verifies` for a member of
the key longer than 20 bytes with an entry that fits in the signature, at any gas and from a head
of shape `Shape i`, every run that ends with no error returns the word of refusal, or reaches the
head of the loop at the next member, with the shape `Shape (i + 1)` and
`signs (verifierAnswers message start) member dg entrySignature = true`: `MemberCheck` for
`(20 < ·)`, with `signs` as the check, over the states that read as `start`. The run is the
encoding of the call data (`Encode.encode_any`) and the call (`long_call_safe`) in a row.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open Encode
open BytecodeLogic

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}
  {message : Message fork}

/-- A member longer than 20 bytes signs when its verifier is `Accepting` the call data that the
code builds for it. -/
theorem signs_of_accepting {start : TransactionState} {key signature : ByteArray}
    {hash m L a N dg : Nat} (hdata : message.data = verifyCalldata key hash signature)
    (h20 : 20 < L) (hk : m + 2 + L ≤ key.size) (hs : a + 3 + N ≤ signature.size)
    (hacc : Accepting message start (beAt message.data (m + 134) 20)
      (encodedCall message.data m (L - 20) dg (a + 3 + sdOf key) N)) :
    signs (verifierAnswers message start) (slice key (m + 2) (m + 2 + L)) dg
      (slice signature (a + 3) (a + 3 + N)) = true := by
  have hsz : (slice key (m + 2) (m + 2 + L)).size = L := by
    rw [Recover.size_slice hk]; omega
  have hv : beAt (slice key (m + 2) (m + 2 + L)) 0 20 = beAt message.data (m + 134) 20 := by
    rw [BytecodeLogic.beAt_slice (by omega), hdata, show m + 134 = 132 + (m + 2 + 0) by omega]
    exact (beAt_key key hash signature (by omega)).symm
  have hsd : sdOf key = 4 + sigOffset key + 32 := by unfold sdOf sigOffset; omega
  rw [encodedCall_spec hdata hsd (by omega) hk hs] at hacc
  unfold signs
  rw [hsz, hv]
  simp only [show L ≠ 20 by omega, ite_false, verifierAnswers]
  exact @decide_eq_true _ (Classical.propDecidable _) hacc

/-- The check of a member longer than 20 bytes, as `MemberCheck` for `(20 < ·)`, with `signs` as
the check and the answers of `verifierAnswers`, over the states that read as `start`. -/
theorem long_check (hfork : .shapella ≤ fork) (meets : Meets Runs runChild)
    {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature) (start : TransactionState)
    {t c dg : Nat} :
    MemberCheck bound runChild
      (fun member entry => signs (verifierAnswers message start) member dg entry)
      (fun st _ => ReadsAs st start) message key signature hash t c dg (20 < ·) := by
  intro i s a m L N size facts state substate rd Q evm hM hR hb hLm hL hmfit _ _ _ _ hN hfit hK
    hstopQ hnextQ
  obtain ⟨p, hp, hpi, hsz, hszi, hfacts⟩ := hM
  subst hfacts
  have hi := hb.index
  have hiK : i * 2 ^ 18 ≤ 255 * 2 ^ 18 := Nat.mul_le_mul_right _ (by omega)
  have hLb : L < 2 ^ 16 := hLm ▸ beAt_lt key m 2
  have hNb : N < 2 ^ 16 := hN ▸ beAt_lt signature (a + 1) 2
  obtain ⟨hq0, hq1, hlen, hsz0, hsz1⟩ := encode_bounds size p L N hLb hNb
  have hp2 : p < 2 ^ 32 := by omega
  refine Safe.of_any (encode_any hfork hb hL hLb hNb hp hp2) (fun e he => ?_) hK
  refine long_call_safe hfork meets hb (List.mem_cons_self ..) (size_encodedCall _ _ _ _ _ _)
    (List.mem_cons_of_mem _ (List.mem_cons_self ..)) ?_ hlen ?_ (by omega) (by omega) hR ?_ ?_ he
  · intro f hf
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl
    · show 32 ≤ p + 32; omega
    · show 32 ≤ 64; omega
  · have := Nat.le_max_left size (p + 2 ^ 18)
    have := Nat.le_max_right size (p + 2 ^ 18)
    have : max size (p + 2 ^ 18) = size ∨ max size (p + 2 ^ 18) = p + 2 ^ 18 := by omega
    omega
  · intro st sub stopped hreads hret
    exact hstopQ stopped ⟨hret.1, hret.2.1, hret.2.2.1, by rw [hret.2.2.2.1]; exact hreads⟩
  · intro st sub rd' next hreads hacc hK'
    refine hnextQ _ _ st sub rd' next ⟨encodeEnd p L N, by omega, ?_, by omega, ?_, rfl⟩ hreads
      (signs_of_accepting hdata hL hmfit hfit hacc) hK'
    · rw [Nat.add_one_mul]; generalize 2 ^ 18 = K at *; omega
    · rw [Nat.add_one_mul]
      have : max size (p + 2 ^ 18) = size ∨ max size (p + 2 ^ 18) = p + 2 ^ 18 := by omega
      generalize 2 ^ 18 = K at *; omega

end CompositeKeyVerifier
