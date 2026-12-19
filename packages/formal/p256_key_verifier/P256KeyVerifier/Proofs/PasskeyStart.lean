import P256KeyVerifier.Proofs.PasskeyGuard
import P256KeyVerifier.Proofs.PasskeyPrefix

/-!
# The passkey header and first Base64 call

A truncated header or authenticator returns false before either allocation.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- Stack retained by the Base64 encoder. -/
def passkeyRest (endAt y x sL sO h kL kO : Nat) : List U256 :=
  w 128 :: 0 :: w endAt :: 0 :: w y :: w x :: w sL :: w sO :: w h :: 164#256 ::
    localsStack 1 y x sL sO h kL kO

/-- Both length checks and the prefix and hash allocations. -/
def PASSKEY_START_GAS : Nat := GUARD_GAS + PREFIX_GAS

/-- The length checks decide between refusal and the first call of Base64. -/
theorem passkey_start (hfork : .fusaka ≤ fork) {y x sL sO h kL kO g : Nat}
    {state : TransactionState} {substate : Substate} {rd sig : ByteArray}
    (hh : h < 2 ^ 256) (hsL : sL < 2 ^ 61) (hsO : sO < 2 ^ 64)
    (hsig : slice message.data sO (sO + sL) = sig)
    (hg : PASSKEY_START_GAS + growth 96 288 ≤ g) :
    HoareGA fork
      (Known CODE message 0x1d6
        (w y :: w x :: w sL :: w sO :: w h :: 164#256 :: localsStack 1 y x sL sO h kL kO)
        96 [(64, wordBytes (w 128))] g state substate rd)
      (fun e => ∃ g', g - PASSKEY_START_GAS - growth 96 288 ≤ g' ∧
        ((sL < 66 + beAt sig 64 2 ∧
          Known CODE message 0xa4 (0 :: localsStack 1 y x sL sO h kL kO)
            96 [(64, wordBytes (w 128))] g' state substate rd e)
        ∨ (66 + beAt sig 64 2 ≤ sL ∧
          Known CODE message 0x4db
            (1#256 :: 1#256 :: w 224 :: w 615 ::
              passkeyRest (66 + beAt sig 64 2) y x sL sO h kL kO)
            288 (prefixFacts h) g' state substate rd e))) := by
  unfold PASSKEY_START_GAS at hg ⊢
  refine Triple.seq (passkey_guard hfork hsL hsO hsig
    (by simp [localsStack, argsStack]) (by omega)) ?_
  intro e he
  obtain ⟨g', hg', ⟨ht, hk⟩ | ⟨ht, hk⟩⟩ := he
  · exact ⟨e, .refl e, g', by omega, .inl ⟨ht, hk⟩⟩
  · obtain ⟨e', run, g'', hg'', hk'⟩ := passkey_prefix hfork hh
      (by simp [localsStack, argsStack]) (by omega) e hk
    exact ⟨e', run, g'', by omega, .inr ⟨ht, hk'⟩⟩

end P256KeyVerifier
