import CompositeKeyVerifier.Proofs.InductionRules
import CompositeKeyVerifier.Proofs.Recover

/-!
# The check of a 20-byte member, against `signs`

`address_check`: on the call data of `verify(key, hash, signature)`, from `_verifies` for a
nonzero 20-byte member of the key with an entry that fits in the signature, at any gas and from a
head of shape `Shape i`, every run that ends with no error returns the word of refusal, or reaches
the head of the loop at the next member, with the shape `Shape (i + 1)` and
`signs answers member dg entrySignature = true`: `MemberCheck` for `(· = 20)`, with `signs` as the
check.
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256 byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}
  {message : Message fork}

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

/-- A 20-byte member signs with a signature from which `recovered` gives its address. -/
theorem signs_of_recovered {answers : Nat → ByteArray → Bool} {key sig : ByteArray}
    {m dg : Nat} (hm : m + 22 ≤ key.size) (h : recovered dg sig % 2 ^ 160 = beAt key (m + 2) 20) :
    signs answers (slice key (m + 2) (m + 22)) dg sig = true := by
  have hs : (slice key (m + 2) (m + 22)).size = 20 := by rw [size_slice hm]; omega
  simp only [signs, hs, ite_true, beAt_slice (show m + 2 + 0 + 20 ≤ m + 22 by omega),
    Nat.add_zero, h, decide_true]

/-- The check of a 20-byte member, as `MemberCheck` for `(· = 20)`, with `signs` as the check:
under a relation `Rel` that holds of every state that reads as one of its states, and under which
the account at address 1 holds no code. -/
theorem address_check (hfork : .shapella ≤ fork) (meets : Meets RunsPrecompile runChild)
    {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    {Rel : TransactionState → Substate → Prop}
    (hcode1 : ∀ st sub, Rel st sub → (st.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hrel : ∀ st sub st' sub', Rel st sub → ReadsAs st' st → Rel st' sub')
    (answers : Nat → ByteArray → Bool) {t c dg : Nat} :
    MemberCheck bound runChild (fun member entry => signs answers member dg entry) Rel message key
      signature hash t c dg (· = 20) := by
  intro i s a m L N size facts state substate rd Q evm hM hR hb _ hL hmfit hA0 _ _ _ hN hfit hK
    hstopQ hnextQ
  subst hL
  obtain ⟨p, hp, hp', hfacts⟩ := hM.ptr hb.index
  subst hfacts
  have hsize : 512 ≤ size := by obtain ⟨_, _, _, h, _⟩ := hM; exact h
  have hA : beAt message.data (m + 134) 20 = beAt key (m + 2) 20 := by
    rw [hdata, show m + 134 = 132 + (m + 2) by omega, beAt_key key hash signature (by omega)]
  have hNb : N < 2 ^ 16 := hN ▸ beAt_lt signature (a + 1) 2
  have hsz := size_verifyCalldata key hash signature
  have hpad := le_padded signature.size
  have hsd : sdOf key = 4 + sigOffset key + 32 := by unfold sdOf sigOffset; omega
  refine address_safe hfork meets hpre (hcode1 _ _ hR) hb hA (hA0 rfl) hNb
    (by rw [hdata]; omega) (by omega) hp' (by omega) ?_ ?_ hK
  · intro st sub e hreads he
    exact hstopQ e ⟨he.1, he.2.1, he.2.2.1, by
      rw [he.2.2.2.1, he.2.2.2.2]; exact hrel _ _ _ _ hR hreads⟩
  · intro st sub rd' e hreads hrec hK'
    rw [hdata, slice_sig hfit] at hrec
    exact hnextQ size _ st sub rd' e hM.succ (hrel _ _ _ _ hR hreads)
      (signs_of_recovered hmfit hrec) hK'

end CompositeKeyVerifier.Recover
