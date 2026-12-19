import P256KeyVerifier.Proofs.Indices

/-!
# Returning from WebAuthnValidation.verify

The result selects the direct return or the probe. A successful probe preserves refusal.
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

/-- Stack retained below Solady's return address. -/
def webFrame (challenge : U256) (args : List U256) : List U256 :=
  0 :: args ++ [1630#256, 0, challenge, w CLIENT_DATA_AT, 0]

/-- Gas for the epilogue, branch and direct return. -/
def WEBAUTHN_RETURN_GAS : Nat := 120

variable {size g : Nat} {rest : List U256} {facts : List (Nat × ByteArray)}
  {state : TransactionState} {substate : Substate} {rd : ByteArray}
  {a b c d e f i j k l challenge : U256}


/-- A successful verification returns directly. -/
theorem webauthn_success (hroom : rest.length + 20 ≤ 1024)
    (hg : WEBAUTHN_RETURN_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x950
        (1#256 :: webFrame challenge [a, b, c, d, e, f, i, j, k, l] ++ rest)
        size facts g state substate rd)
      (fun evm => ∃ g', g - WEBAUTHN_RETURN_GAS ≤ g' ∧
        Known CODE message 0x33b (1#256 :: rest) size facts g' state substate rd evm) := by
  unfold WEBAUTHN_RETURN_GAS at hg ⊢
  simp only [webFrame, List.cons_append, List.nil_append]
  iterate 33 gstep
  refine Triple.of_imp fun _ h => ⟨_, ?_, h⟩
  omega

/-- A failed verification calls the probe. -/
theorem webauthn_probe (hroom : rest.length + 20 ≤ 1024)
    (hg : WEBAUTHN_RETURN_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x950
        (0#256 :: webFrame challenge [a, b, c, d, e, f, i, j, k, l] ++ rest)
        size facts g state substate rd)
      (fun evm => ∃ g', g - WEBAUTHN_RETURN_GAS ≤ g' ∧
        Known CODE message 0x95f
          (1647#256 :: 0 :: challenge :: w CLIENT_DATA_AT :: 0 :: rest)
          size facts g' state substate rd evm) := by
  unfold WEBAUTHN_RETURN_GAS at hg ⊢
  simp only [webFrame, List.cons_append, List.nil_append]
  iterate 26 gstep
  refine Triple.of_imp fun _ h => ⟨_, ?_, h⟩
  omega

/-- A positive probe returns the failed verification. -/
theorem webauthn_refusal (hroom : rest.length + 20 ≤ 1024)
    (hg : WEBAUTHN_RETURN_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x66f
        (1#256 :: 0 :: challenge :: w CLIENT_DATA_AT :: 0 :: rest) size facts g state substate rd)
      (fun evm => ∃ g', g - WEBAUTHN_RETURN_GAS ≤ g' ∧
        Known CODE message 0x33b (0#256 :: rest) size facts g' state substate rd evm) := by
  unfold WEBAUTHN_RETURN_GAS at hg ⊢
  iterate 11 gstep
  refine Triple.of_imp fun _ h => ⟨_, ?_, h⟩
  omega

end P256KeyVerifier
