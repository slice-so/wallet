import P256KeyVerifier.Proofs.PasskeySlice

/-!
# Passkey length checks

The length field is read only after the fixed header fits in the signature.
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

/-- Both checks, including the slice, conversion, checked addition and refusal epilogue. -/
def GUARD_GAS : Nat := 500

local macro "guard_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm [beAt_mask2, Nat.mul_div_cancel]; gstep)))

-- The long branch crosses three helpers before the second length check.
set_option maxHeartbeats 3200000 in
/-- The guarded entry to the prefix allocation, or a return with zero. -/
theorem passkey_guard (hfork : .fusaka ≤ fork) {y x sL sO h g : Nat}
    {rest : List U256} {state : TransactionState} {substate : Substate} {rd sig : ByteArray}
    (hsL : sL < 2 ^ 61) (hsO : sO < 2 ^ 64) (hsig : slice message.data sO (sO + sL) = sig)
    (hroom : rest.length + 24 ≤ 1024) (hg : GUARD_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x1d6 (w y :: w x :: w sL :: w sO :: w h :: 164#256 :: rest)
        96 [(64, wordBytes (w 128))] g state substate rd)
      (fun e => ∃ g', g - GUARD_GAS ≤ g' ∧
        ((sL < 66 + beAt sig 64 2 ∧
          Known CODE message 0xa4 (0 :: rest) 96 [(64, wordBytes (w 128))] g' state substate rd e)
        ∨ (66 + beAt sig 64 2 ≤ sL ∧
          Known CODE message 0x220
            (w (66 + beAt sig 64 2) :: 0 :: w y :: w x :: w sL :: w sO :: w h :: 164#256 :: rest)
            96 [(64, wordBytes (w 128))] g' state substate rd e))) := by
  unfold GUARD_GAS at hg ⊢
  by_cases hshort : sL < 66
  · layout_until 0xa4
    refine Triple.of_imp fun _ hk => ⟨_, ?_, .inl ⟨by omega, hk⟩⟩
    omega
  layout_until 0xfa4
  refine Triple.seq (passkey_slice (a := 64) (b := 66) (ret := 0x1f6) hfork
    (by decide) (by omega) (by omega) (by decide) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
    (by simp only [List.length_cons]; omega) (by unfold SLICE_GAS; omega)) ?_
  refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
  unfold SLICE_GAS at hg'
  have hl := beAt2_lt message.data (sO + 64)
  have he : beAt sig 64 2 = beAt message.data (sO + 64) 2 := by
    rw [← hsig, beAt_slice (by omega)]
  rw [he]
  simp only [Nat.reduceSub]
  guard_until 0x20d
  cnorm [beAt_mask2, Nat.mul_div_cancel, Nat.add_comm _ 66]
  by_cases ht : sL < 66 + beAt message.data (sO + 64) 2
  · layout_until 0xa4
    refine Triple.of_imp fun _ hk => ⟨_, ?_, .inl ⟨ht, hk⟩⟩
    omega
  · layout_until 0x220
    refine Triple.of_imp fun _ hk => ⟨_, ?_, .inr ⟨by omega, hk⟩⟩
    omega

end P256KeyVerifier
