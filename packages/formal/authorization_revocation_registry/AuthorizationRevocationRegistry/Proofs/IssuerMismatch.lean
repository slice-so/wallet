import AuthorizationRevocationRegistry.Proofs.IssuerInvalid

/-! # Refusals after the precompile call -/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate}

variable {g issuer id hash off r s v : Nat}

-- The comparison short-circuits on a zero address.
set_option maxHeartbeats 2000000 in
/-- Zero and mismatched addresses both return false to the caller. -/
theorem issuerMismatch (hf : .shapella ≤ fork) {out : ByteArray} {val : Nat}
    (hi : issuer < 2 ^ 160) (bad : ¬(val % 2 ^ 160 ≠ 0 ∧ val % 2 ^ 160 = issuer))
    (hg : 300 ≤ g) :
    HoareGA fork (Known CODE message 0x5bd (1 :: issuerRest issuer id hash off r s v)
      736 [(546, wordBytes (w val)), (64, wordBytes 578#256)] g state substate out) Failed := by
  have hm : bitwiseAnd (w val) 1461501637330902918203684832716283019655932542975#256 =
      w (val % 2 ^ 160) := (BitVec.and_comm ..).trans (and_mask160 rfl)
  have hv := Nat.mod_lt val (by decide : 0 < 2 ^ 160)
  have growth' : growth 736 (578 + 32) = 0 := by decide
  unfold issuerRest issuerTail
  by_cases hz : val % 2 ^ 160 = 0
  · issuerUntil 1203 [hm, hz, isZero_one, isZero_zero]
    refine Triple.seq (Triple.of_imp fun _ h => h.mono
      (fewer := [(64, wordBytes 578#256)]) (by simp [w])) ?_
    exact issuerRevert (p := 578) hf (by decide) (by decide) (by rw [growth']; omega)
  · have ne : val % 2 ^ 160 ≠ issuer := fun h => bad ⟨hz, h⟩
    issuerUntil 1203 [hm, hz, ne, Ne.symm ne, isZero_one, isZero_zero, and_mask160
      (rfl : val % 2 ^ 160 = val % 2 ^ 160), and_mask160 (Nat.mod_eq_of_lt hi)]
    refine Triple.seq (Triple.of_imp fun _ h => h.mono
      (fewer := [(64, wordBytes 578#256)]) (by simp [w])) ?_
    exact issuerRevert (p := 578) hf (by decide) (by decide) (by rw [growth']; omega)

/-- A failed precompile call copies its empty return data and reverts. -/
theorem issuerFailedCall (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hk : Known CODE message 0x5bd (0 :: issuerRest issuer id hash off r s v)
      736 [] g state substate .empty e) : Safe bound runner Q e := by
  refine Safe.of_known (extra := 50) (pc' := 0x5c7)
    (rest' := 0 :: 0 :: 0 :: 1 :: issuerRest issuer id hash off r s v)
    (size' := 736) (facts' := []) (st := state) (ss := substate) (rd' := .empty)
    (gas' := g + 50 - 28) hk ?_ ?_
  · unfold issuerRest issuerTail
    issuerUntil 1476 [isZero_zero, isZero_one]
    refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hf)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_gas) (by evm_room)) ?_
    ggoto []
  intro gas next h
  refine empty_copy_safe (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE]) ?_ h
  intro gas' last h'
  refine Safe.of_any (any_of (cost := 4) (R := Failed) (fun _ _ h => h) ?_)
    (fun _ h => Safe.of_failed h) ⟨_, h'⟩
  intro n hn
  unfold issuerRest issuerTail
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  gstep
  exact emptyRevert (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])

end AuthorizationRevocationRegistry
