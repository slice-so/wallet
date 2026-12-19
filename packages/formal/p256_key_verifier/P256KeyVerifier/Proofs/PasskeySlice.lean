import P256KeyVerifier.Proofs.Copies

/-!
# Checked calldata slices

The helper checks the bounds and returns a length and an absolute offset.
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

/-- Both bounds checks, the offset calculation and the return. -/
def SLICE_GAS : Nat := 100

/-- The five calls of the slice helper share the same bounds checks. -/
theorem passkey_slice (hfork : .fusaka ≤ fork) {off len a b ret size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (ha : a ≤ b) (hb : b ≤ len) (hl : len < 2 ^ 256)
    (hr : ret < 2 ^ 256) (hret : isValidJumpDest (validJumpDestinations CODE) ret = true)
    (hroom : rest.length + 9 ≤ 1024) (hg : SLICE_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0xfa4 (w off :: w len :: w a :: w b :: w ret :: rest)
        size facts g state substate rd)
      (fun e => ∃ g', g - SLICE_GAS ≤ g' ∧
        Known CODE message ret (w (b - a) :: w (off + a) :: rest)
          size facts g' state substate rd e) := by
  unfold SLICE_GAS at hg ⊢
  layout_until 0xfca
  cnorm [Nat.add_comm a off]
  refine Triple.seq (Known.of_atGA fun _ => jumpGA (by layout_code)
    (by layout_code) (by omega) (by rw [w_toNat hr]; exact hret)) ?_
  rw [w_toNat hr]
  refine Triple.of_imp fun _ h => ⟨_, ?_, h⟩
  omega

end P256KeyVerifier
