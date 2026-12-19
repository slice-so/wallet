import AuthorizationRevocationRegistry.Proofs.IssuerInput

/-! # The return of ECRECOVER and the issuer comparison -/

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

open GasCosts

variable {g issuer id hash off r s v : Nat}

macro "issuerUntil " n:num " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | gstep | (cnorm [$ls,*]; gstep)))

/-- The words retained by the caller of the precompile. -/
def issuerRest (issuer id hash off r s v : Nat) :=
  w 706 :: 1 :: 0 :: w v :: w s :: w r :: 0 :: issuerTail issuer id hash off 65

-- The two masks are applied in opposite orders on this path.
set_option maxHeartbeats 1500000 in
/-- A nonzero address matching the issuer takes the jump to the revocation. -/
theorem issuerReturn {out : ByteArray} {val : Nat} (hi : issuer < 2 ^ 160)
    (he : val % 2 ^ 160 = issuer) (hne : issuer ≠ 0) (hg : 157 ≤ g) :
    HoareGA fork (Known CODE message 0x5bd (1 :: issuerRest issuer id hash off r s v)
      736 [(546, wordBytes (w val)), (64, wordBytes 578#256)] g state substate out)
      (Known CODE message 0x4bf
        [w hash, w 65, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        736 [(64, wordBytes (w 578))] (g - 157) state substate out) := by
  have hm : bitwiseAnd (w val) 1461501637330902918203684832716283019655932542975#256 =
      w issuer := (BitVec.and_comm ..).trans (and_mask160 he)
  have heq : equal (w issuer) (w issuer) = 1 := by simp [equal]
  have hz : isZero (w issuer) = 0 := by rw [isZero_w (by omega), ite_eq_right hne]
  unfold issuerRest issuerTail
  issuerUntil 1215 [hm, hz, heq, isZero_one, isZero_zero, and_mask160 he,
    and_mask160 (Nat.mod_eq_of_lt hi)]
  refine Triple.of_imp fun e h => ?_
  exact h.mono (by simp [w])

end AuthorizationRevocationRegistry
