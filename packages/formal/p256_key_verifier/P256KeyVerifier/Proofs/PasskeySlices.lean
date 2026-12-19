import P256KeyVerifier.Proofs.PasskeyTail
import P256KeyVerifier.Proofs.PasskeySlice

/-!
# Selecting the tail and authenticator slices

The checked offsets supply the arguments to the packed encoder and authenticator copy.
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

local macro "layout_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

local macro "layout_code" : tactic => `(tactic| evm_code [CODE, CODE_NAT, CODE_SIZE])

/-- Stack setup and the checked slice at either site. -/
def SELECT_GAS : Nat := SLICE_GAS + 100

variable {size g off n endAt h y x : Nat} {rest : List U256}
  {state : TransactionState} {substate : Substate} {rd : ByteArray}

/-- The tail starts just after the authenticator. -/
theorem passkey_select_tail (hfork : .fusaka ≤ fork) (ha : endAt ≤ n) (hl : n < 2 ^ 61)
    (hroom : rest.length + 24 ≤ 1024) (hg : SELECT_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x267
        (w 288 :: w 128 :: 0 :: w endAt :: 0 :: w y :: w x :: w n :: w off :: w h :: rest)
        size (packedInputs (base64url (word h))) g state substate rd)
      (fun e => ∃ g', g - SELECT_GAS ≤ g' ∧
        Known CODE message 0x1071
          (w 428 :: w (n - endAt) :: w (off + endAt) :: w 288 :: w 128 :: 646#256 ::
            0 :: w endAt :: 0 :: w y :: w x :: w n :: w off :: w h :: rest)
          size (packedInputs (base64url (word h))) g' state substate rd e) := by
  unfold SELECT_GAS at hg ⊢
  layout_until 0xfa4
  refine Triple.seq (passkey_slice (ret := 0x273) hfork ha (Nat.le_refl n) (by omega)
    (by decide) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
    (by simp only [List.length_cons]; omega) (by omega)) ?_
  refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
  unfold packedInputs
  layout_until 0x1071
  refine Triple.of_imp fun _ hk => ⟨_, ?_, hk⟩
  omega

/-- The authenticator starts at byte 66. -/
theorem passkey_select_auth (hfork : .fusaka ≤ fork) {fs : List (Nat × ByteArray)}
    (hb : 66 ≤ endAt) (ha : endAt ≤ n) (hl : n < 2 ^ 61)
    (hroom : rest.length + 24 ≤ 1024) (hg : SELECT_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x2b5
        (w CLIENT_DATA_AT :: 0 :: w endAt :: 0 :: w y :: w x :: w n :: w off :: w h :: rest)
        size fs g state substate rd)
      (fun e => ∃ g', g - SELECT_GAS ≤ g' ∧
        Known CODE message 0x2c7
          (w (endAt - 66) :: w (off + 66) :: w h :: 827#256 :: w CLIENT_DATA_AT ::
            w endAt :: 0 :: w y :: w x :: w n :: w off :: w h :: rest)
          size fs g' state substate rd e) := by
  unfold SELECT_GAS at hg ⊢
  layout_until 0xfa4
  refine Triple.seq (passkey_slice (ret := 0x2c7) hfork hb ha (by omega)
    (by decide) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
    (by simp only [List.length_cons]; omega) (by omega)) ?_
  exact Triple.of_imp fun _ ⟨g', hgas, hk⟩ => ⟨g', by omega, hk⟩

end P256KeyVerifier
