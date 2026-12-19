import CompositeKeyVerifier.Proofs.RecoverEntry
import BytecodeLogic.Frames

/-!
# After the call to ECRECOVER

From the instruction after the STATICCALL (`0x6b0`), the code reads the address at `0x40` when the
call returned 32 bytes and 0 when it returned none (`mload(xor(returndatasize(), 0x60))`, `0x60`
cleared), restores the free memory pointer and compares the address with the member: equal, the
count of members signed grows by one and the loop moves to the next member (`after_call_eq`);
otherwise `verify` returns the word of refusal (`after_call_ne`, `after_call_empty`).
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- RETURNDATASIZE in a known frame. -/
macro "rdsstep " hf:term : tactic => `(tactic| (
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) $hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_gas)
    (by evm_room)) ?_))

/- The path is up to 50 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- The address recovered is the member: one more member signed, the next member at the head of
the loop, the free memory pointer restored. -/
theorem after_call_eq (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg N A V : Nat} {flag : U256}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hrd : rd.size = 32)
    (heq : V % 2 ^ 160 = A) {p size : Nat} (hsize : 128 ≤ size) (hg : 300 ≤ gas) :
    HoareGA fork (Known CODE message 1712
        (flag :: callRest N A i s a m dg c t sigLen sd hash keyLen p) size [(64, wordBytes (w V))]
        gas state substate rd)
      (Known CODE message 688 (headStack (i + 1) (s + 1) (a + 3 + N) (m + 22) dg c t sigLen sd hash
        keyLen) size [(64, wordBytes (w p))] (gas - 230) state substate rd) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hs1 : w (s + 1) ≠ 0 := w_succ_ne (by omega)
  unfold callRest headStack
  rgo [hrd, Nat.reduceXor]
  rdsstep hfork
  rw [hrd]
  rgountil 1231 [hrd, Nat.reduceXor, beAt_mask20, mul_pow_div]
  refine Triple.seq keep_first ?_
  rgountil 688 [and_mask160 heq, isZero_one, isZero_zero, sub_max (x := s) (by omega)]
  rw [one_add_w, one_add_w, show a + (3 + N) = a + 3 + N by omega]
  exact Triple.of_imp fun _ h => h

/- The path is up to 50 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- Another address recovered: `verify` refuses. -/
theorem after_call_ne (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg N A V : Nat} {flag : U256}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hrd : rd.size = 32) (hA : A < 2 ^ 160)
    (hne : V % 2 ^ 160 ≠ A) {p size : Nat} (hsize : 128 ≤ size) (hp : 96 ≤ p) (hp' : p < 2 ^ 254)
    (hg : 300 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 1712
        (flag :: callRest N A i s a m dg c t sigLen sd hash keyLen p) size [(64, wordBytes (w V))]
        gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  unfold callRest headStack
  rgo [hrd, Nat.reduceXor]
  rdsstep hfork
  rw [hrd]
  rgountil 1231 [hrd, Nat.reduceXor, beAt_mask20, mul_pow_div]
  refine Triple.seq keep_first ?_
  have hR : V % 2 ^ 160 < 2 ^ 160 := Nat.mod_lt _ (by decide)
  rgo [and_mask160 (rfl : V % 2 ^ 160 = V % 2 ^ 160), hne, isZero_one, isZero_zero]
  exact return_refusal_at hp'

/- The path is up to 50 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- No return data, the call having failed or returned nothing: the code reads 0, which is no
member, and `verify` refuses. -/
theorem after_call_empty (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg N A : Nat} {flag : U256}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hA : A < 2 ^ 160) (hA0 : A ≠ 0)
    {p size : Nat} (hsize : 128 ≤ size) (hp : 96 ≤ p) (hp' : p < 2 ^ 254)
    (hg : 300 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 1712
        (flag :: callRest N A i s a m dg c t sigLen sd hash keyLen p) size [] gas state substate
        .empty)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hA0' : (0 = A) = False := by simp; omega
  unfold callRest headStack
  rgo []
  rdsstep hfork
  rw [ByteArray.size_empty]
  rgountil 1231 [Nat.reduceXor]
  refine Triple.seq keep_first ?_
  rgo [and_mask160 (rfl : (0 : Nat) % 2 ^ 160 = 0), hA0', isZero_one, isZero_zero]
  exact return_refusal_at hp'

end CompositeKeyVerifier.Recover
