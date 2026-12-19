import P256KeyVerifier.Proofs.SignatureCall
import P256KeyVerifier.Proofs.ProbeInput

/-!
# The two tests of hasPrecompileOrVerifier

A successful return from the probe leads to a comparison of its first word with one.
The disjunction with the size of the fallback code is normalized to a boolean.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {rd : ByteArray} {m size g h r s x y : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}

def probeAccess (fork : Fork) (ss : Substate) :=
  externalBaseCost fork (decide (toAddressMasked (w FALLBACK_VERIFIER) ∉ ss.accessedAddresses))

theorem probeAccess_le (hf : .fusaka ≤ fork) : probeAccess fork substate ≤ 3100 :=
  externalBaseCost_le (Nat.le_trans (by decide) hf) _

private theorem probeOr {c : ByteArray} {v : U256}
    (hok : v = 1 ∨ c.size % 2 ^ 256 ≠ 0) :
    isZero (isZero (bitwiseOr (w c.size) (equal (1#256) v))) = 1 := by
  have hn : bitwiseOr (w c.size) (equal (1#256) v) ≠ 0 := by
    intro he
    have hh := congrArg BitVec.toNat he
    simp only [bitwiseOr, BitVec.toNat_or, BitVec.toNat_ofNat, w,
      show BitVec.toNat (0 : U256) = 0 from rfl, Nat.or_eq_zero_iff] at hh
    rcases hok with rfl | hc
    · exact absurd hh.2 (by decide)
    · exact hc hh.1
  simp only [isZero, hn, ite_false]
  rfl

/- The two jumps and the lookup preserve the original ranges below the pointer. -/
set_option maxHeartbeats 1500000 in
/-- The successful probe path, with either test true. -/
theorem probeReturn (hf : .fusaka ≤ fork) {v : U256} {c : ByteArray}
    (hm : m < 2 ^ 256) (hstack : rest.length ≤ 1013)
    (hc : state.getCode (state.getAccount (toAddressMasked (w FALLBACK_VERIFIER))).codeHash =
      .ok c) (hok : v = 1 ∨ c.size % 2 ^ 256 ≠ 0) (hg : 68 + probeAccess fork substate ≤ g) :
    HoareGA fork (Known CODE message 0xdce
        (1 :: w m :: 0 :: 2408#256 :: 0 :: 1647#256 :: rest) size
        ((m, wordBytes v) :: facts) g state substate rd)
      (Known CODE message 0x66f (1#256 :: rest) size facts (g - (68 + probeAccess fork substate))
        (state.recordAccountRead (toAddressMasked (w FALLBACK_VERIFIER)))
        { substate with
          accessedAddresses := substate.accessedAddresses.insert (toAddressMasked
            (w FALLBACK_VERIFIER)) } rd) := by
  unfold probeAccess at *
  iterate 3 gstep
  refine Triple.seq (mload_wGA hm (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (List.mem_cons_self ..) (by omega)) ?_
  iterate 8 gstep
  refine Triple.seq (extcodesize_knownGA (addr := w FALLBACK_VERIFIER)
    (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hc rfl (by omega)) ?_
  iterate 7 gstep
  rw [probeOr hok]
  apply Triple.of_imp
  intro e hk
  exact changeGas (hk.mono (fun _ h => List.mem_cons_of_mem _ h)) (by omega)

end P256KeyVerifier
