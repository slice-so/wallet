import P256KeyVerifier.Proofs.PasskeySlice

/-!
# Reading both signature scalars

Each fixed slice is a full word, so the short conversion branches are unreachable.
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

/-- Both slices and conversions, and the argument setup. -/
def SCALAR_GAS : Nat := 500

local macro "read_slice " a:num b:num ret:num : tactic =>
  `(tactic| (
    layout_until 0xfa4
    refine Triple.seq (passkey_slice (a := $a) (b := $b) (ret := $ret) (by assumption)
      (by decide) (by omega) (by omega) (by decide) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
      (by simp only [List.length_cons]; omega) (by unfold SLICE_GAS; omega)) ?_
    refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
    unfold SLICE_GAS at hg'
    simp only [Nat.reduceSub, Nat.add_zero]))

-- The two scalar reads cross the same two helpers at distinct return addresses.
set_option maxHeartbeats 3200000 in
/-- The two full words at the head of the signature reach WebAuthnValidation.verify. -/
theorem passkey_scalars (hfork : .fusaka ≤ fork) {size g off n h y x p endAt : Nat}
    {rest : List U256} {state : TransactionState} {substate : Substate} {rd sig : ByteArray}
    {fs : List (Nat × ByteArray)} (hn : 66 ≤ n) (hl : n < 2 ^ 61) (ho : off < 2 ^ 64)
    (hsig : slice message.data off (off + n) = sig)
    (hroom : rest.length + 30 ≤ 1024) (hg : SCALAR_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x2f6
        (w (off + 66) :: 0 :: w (endAt - 66) :: w (endAt - 66) :: w (off + 66) :: w p :: w h ::
          827#256 :: w CLIENT_DATA_AT :: w endAt :: 0 :: w y :: w x :: w n :: w off :: w h :: rest)
        size fs g state substate rd)
      (fun e => ∃ g', g - SCALAR_GAS ≤ g' ∧
        Known CODE message 0x5e8
          (w y :: w x :: w (beAt sig 32 32) :: w (beAt sig 0 32) :: 1#256 ::
            w CLIENT_DATA_AT :: w p :: w h :: 827#256 :: w CLIENT_DATA_AT :: w endAt ::
            0 :: w y :: w x :: w n :: w off :: w h :: rest) size fs g' state substate rd e) := by
  unfold SCALAR_GAS at hg ⊢
  read_slice 0 32 0x30c
  layout_until 0x315
  cnorm []
  gstep; gstep; gstep
  rw [show (0 : U256) = w 0 from rfl, shr_w 0 (by decide) (beAt32_lt _ _),
    Nat.pow_zero, Nat.div_one]
  layout_until 0xfa4
  refine Triple.seq (passkey_slice (a := 32) (b := 64) (ret := 811) (len := n) (off := off)
    hfork (by decide) (by omega) (by omega) (by decide)
    (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
    (by simp only [List.length_cons]; omega) (by unfold SLICE_GAS; omega)) ?_
  refine Triple.exists_pre fun g₂ => Triple.pure_pre fun hg₂ => ?_
  unfold SLICE_GAS at hg₂
  simp only [Nat.reduceSub]
  layout_until 0x5e8
  rw [← hsig, beAt_slice (by omega), beAt_slice (by omega)]
  cnorm []
  refine Triple.of_imp fun _ hk => ⟨_, ?_, hk⟩
  omega

end P256KeyVerifier
