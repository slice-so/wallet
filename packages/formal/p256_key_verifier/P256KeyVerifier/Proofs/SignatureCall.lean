import P256KeyVerifier.Proofs.SignatureReturn
import P256KeyVerifier.Proofs.SignatureInput

/-!
# GAS and STATICCALL at the two calls to P256VERIFY

The two sites differ in the destination of the output. The call asks for all the remaining
gas and pays the access charge and 6900 gas.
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
  {substate : Substate} {rd input : ByteArray} {pc m size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)} {b : U256}

def p256Output (input : ByteArray) : ByteArray :=
  if precompileValid input then word 1 else .empty

theorem p256Run (hf : .fusaka ≤ fork) (hs : input.size = 160) (n : Nat) (hg : 6900 ≤ n) :
    Precompiles.run fork (toAddressMasked 256#256).toU256.toNat input n =
      some (.ok (p256Output input)) :=
  run_p256_ok hf hs hg

/-- All gas after GAS, with enough left after a cold access and the forwarding limit. -/
theorem p256Call_on (hf : .fusaka ≤ fork) (hlt : pc + 1 < CODE.size)
    (hgas : CODE[pc]'(by omega) = 0x5a) (hcall : CODE[pc + 1] = 0xfa)
    (hp : PrecompileReady message state (toAddressMasked 256))
    (hin : (m, input) ∈ facts) (hs : input.size = 160) (hm : m < 2 ^ 256)
    (hi : m + 160 ≤ size) (ho : b.toNat + 32 ≤ size)
    (hd : message.depth + 1 ≤ STACK_DEPTH_LIMIT) (hstack : rest.length ≤ 1018)
    (hg : 10012 ≤ g) (hw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message pc (256#256 :: w m :: 160#256 :: b :: 32#256 :: rest)
        size facts g state substate rd)
      (fun e => ∃ gas st ss, g - 9902 ≤ gas ∧ ReadsAs st state ∧
        Known CODE message (pc + 2) (1 :: rest) size
        (callFacts b 32#256 (p256Output input) facts) gas st ss (p256Output input) e) := by
  have hb : Fork.berlin ≤ fork := Nat.le_trans (by decide) hf
  have cb := BytecodeLogic.callBaseCost_le hb
    (decide (toAddressMasked 256#256 ∉ substate.accessedAddresses))
  refine HoareOn.seq (HoareOn.of_hoare (Known.of_at fun _ =>
    gas_rule (by omega) hgas (by omega) (by evm_room))) ?_
  refine HoareOn.consequence (precompileCall_on (to := 256#256) (a := w m) (n := 160#256)
    (b := b) (k := 32#256) (price := 6900) (input := input)
    (Nat.le_trans (by decide) hf) hlt hcall hp (isPrecompile_p256 hf)
    (by rw [w_toNat hm]; exact hin) hs (by rw [w_toNat hm]; exact hi) ho
    (price_p256 hf) (p256Run hf hs) hd (by omega) ?_) (fun _ h => h) ?_
  · rw [show (BitVec.ofNat 256 (g - 2)).toNat = g - 2 from w_toNat (by omega),
      subCall_all hb (by omega)]
    unfold maxMessageCallGas
    omega
  · rintro e ⟨st, ss, reads, -, hk⟩
    exact ⟨_, st, ss, by omega, reads, hk⟩

end P256KeyVerifier
