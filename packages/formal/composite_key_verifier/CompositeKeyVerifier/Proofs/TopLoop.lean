import CompositeKeyVerifier.Proofs.Induction
import CompositeKeyVerifier.Proofs.AnyStart
import CompositeKeyVerifier.Proofs.Top

/-!
# A call of `verify`, from the checks of its members

A message call of `verify(key, hash, signature)` to `CODE`, as `processMessage` runs it with any
gas, that ends with no error returns the word of refusal, or the word of acceptance when
`verifyWalk check key signature` holds (`verify_ends`), when the checks of members meet
`MemberCheck` under `processMessage`'s runner. When each check that passes implies that the member
signs, acceptance gives `accepts` (`verify_accepts`).
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork}

theorem digest_lt (self hash : Nat) : digest self hash < 2 ^ 256 := by
  unfold digest
  exact BitVec.isLt _

/-- The words of acceptance and of refusal differ. -/
theorem resultWord_true_ne_false : resultWord true ≠ resultWord false := by decide

/-- A call of `verify(key, hash, signature)` that ends with no error ends with a state and
substate of `Rel` and returns the word of refusal, or the word of acceptance when the walk of
`_verify` with `check` returns `true`. -/
theorem verify_ends (hfork : .shapella ≤ fork) {message : Message fork}
    {state : State.TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    {check : ByteArray → ByteArray → Bool} {Rel : State.TransactionState → Substate → Prop}
    (hrel : Rel state substate)
    (haddr : MemberCheck message.gas (processRunner fork message.gas) check Rel message key
      signature hash (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat
      (digest message.currentTarget.toU256.toNat hash) (· = 20))
    (hlong : MemberCheck message.gas (processRunner fork message.gas) check Rel message key
      signature hash (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat
      (digest message.currentTarget.toU256.toNat hash) (20 < ·))
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    Ends Rel (verifyWalk check key signature) stopped := by
  refine processMessage_of_safe hfork hvalue hprecompile ?_ hrun herr
  refine before_loop_safe hfork hvalue hdata hhash hkey hsig
    (fun _ e he => ⟨by rw [he.2.2.2.1, he.2.2.2.2]; exact hrel, .inl he.2.2.1⟩) ?_
    ⟨_, known_of_at_empty (at_startFrame hcode state substate)⟩
  intro hgood evm hstart
  obtain ⟨h2, h1, hct⟩ := hgood
  have hw : verifyWalk check key signature =
      walk check key signature (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat 0 2 0 0 := by
    unfold verifyWalk
    have h2' : ¬key.size < 2 := by omega
    have hh : ¬((byteAtOrZero key 0).toNat = 0 ∨
        (byteAtOrZero key 1).toNat < (byteAtOrZero key 0).toNat) := by omega
    simp only [h2', hh, ↓reduceIte]
  rw [hw]
  have hkp := padded_lt key.size
  have hb : HeadBounds 0 0 0 2 (byteAtOrZero key 1).toNat (byteAtOrZero key 0).toNat
      signature.size (sdOf key) key.size (digest message.currentTarget.toU256.toNat hash) :=
    ⟨by omega, by omega, by unfold sdOf; omega, by decide, by decide, by decide, by decide,
      (byteAtOrZero key 1).toNat_lt, (byteAtOrZero key 0).toNat_lt, digest_lt _ _⟩
  exact loop hfork hdata haddr hlong _ 0 2 0 0 rfl (Nat.zero_le _) h2 (Nat.zero_le _)
    (Nat.zero_le _) hb _ _ state substate .empty evm shape_start hrel hstart

/-- With checks that pass only when the member signs, a call of `verify` that ends with no error
and returns the word of acceptance has a key and a signature that `accepts`. -/
theorem verify_accepts (hfork : .shapella ≤ fork) {message : Message fork}
    {state : State.TransactionState} {substate : Substate}
    {key signature : ByteArray} {hash : Nat}
    (hcode : message.code = CODE) (hdata : message.data = verifyCalldata key hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hkey : key.size < 2 ^ 61) (hsig : signature.size < 2 ^ 61)
    {check : ByteArray → ByteArray → Bool} {Rel : State.TransactionState → Substate → Prop}
    (hrel : Rel state substate)
    (haddr : MemberCheck message.gas (processRunner fork message.gas) check Rel message key
      signature hash (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat
      (digest message.currentTarget.toU256.toNat hash) (· = 20))
    (hlong : MemberCheck message.gas (processRunner fork message.gas) check Rel message key
      signature hash (byteAtOrZero key 0).toNat (byteAtOrZero key 1).toNat
      (digest message.currentTarget.toU256.toNat hash) (20 < ·))
    {answers : Nat → ByteArray → Bool}
    (hcheck : ∀ member entry, check member entry = true →
      signs answers member (digest message.currentTarget.toU256.toNat hash) entry = true)
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) (hout : stopped.output = resultWord true) :
    accepts answers message.currentTarget.toU256.toNat key hash signature := by
  obtain ⟨-, hf | ⟨-, hw⟩⟩ := verify_ends hfork hcode hdata hvalue hprecompile hhash hkey hsig
    hrel haddr hlong hrun herr
  · exact absurd (hout.symm.trans hf) resultWord_true_ne_false
  · exact accepts_of_verifyWalk hcheck hw

end CompositeKeyVerifier
