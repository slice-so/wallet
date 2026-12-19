import CompositeKeyVerifier.Proofs.Member
import CompositeKeyVerifier.Proofs.RecoverSteps
import CompositeKeyVerifier.Proofs.RecoverBytes

/-!
# From `_verifies` to the call to ECRECOVER

For a 20-byte member, from `_verifies` (`0x51b`) with memory of any size from 128 bytes and the
free memory pointer at `p`: an entry's signature of 64 bytes (`to_call64`) or 65 bytes
(`to_call65`) reaches the GAS before the STATICCALL to ECRECOVER (`0x6ae`), with the hash and the
signature's `v`, `r` and `s` written at `0x00`-`0x80` (`facts64`, `facts65`); a signature of
another length makes `verify` return the word of refusal, written at `p` from `0x60` up
(`other_refuses`), as `tryRecover` returns no address.
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The stack below the operands of the call to ECRECOVER, with the free memory pointer `p` that the
code saved. -/
def callRest (N A i s a m dg c t sigLen sd hash keyLen p : Nat) : List U256 :=
  w p :: 0 :: w N :: w (a + 3 + sd) :: w dg :: 1371#256 :: w A :: 0 :: w N :: w (a + 3 + sd) ::
    w dg :: w 20 :: w (m + 134) :: 1227#256 :: w (a + 3 + N) :: w (m + 22) ::
    headStack i s a m dg c t sigLen sd hash keyLen

/-- The words that the code writes for a 64-byte signature at `off` of `data`, with the hash. -/
def facts64 (data : ByteArray) (off dg : Nat) : List (Nat × ByteArray) :=
  [(0, wordBytes (w dg)), (96, wordBytes (w (beAt data (off + 32) 32 % 2 ^ 255))),
    (64, wordBytes (w (beAt data off 32))), (32, wordBytes (w (beAt data (off + 32) 32 / 2 ^ 255 + 27)))]

/-- The words that the code writes for a 65-byte signature at `off` of `data`, with the hash. -/
def facts65 (data : ByteArray) (off dg : Nat) : List (Nat × ByteArray) :=
  [(0, wordBytes (w dg)), (64, ⟨(bufferRead data off 64).toArray⟩),
    (32, wordBytes (w (beAt data (off + 64) 32 / 2 ^ 248)))]

/- Each path is up to 70 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- A signature that is neither 64 nor 65 bytes long recovers no address: `verify` refuses. -/
theorem other_refuses (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg A N : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hA : beAt message.data (m + 134) 20 = A)
    (hA0 : A ≠ 0) (hN : N < 2 ^ 16) (h64 : N ≠ 64) (h65 : N ≠ 65) {p size : Nat} (hp : 96 ≤ p)
    (hp' : p < 2 ^ 254) (hg : 1000 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known CODE message 1307 (verifiesStack N 20 i s a m dg c t sigLen sd hash keyLen)
      size [(64, wordBytes (w p))] gas state substate rd)
      (Returned state substate false) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hAb : A < 2 ^ 160 := hA ▸ beAt20_lt message.data (m + 134)
  have h64' : (64 = N) = False := by simp; omega
  have h65' : (65 = N) = False := by simp; omega
  unfold verifiesStack headStack
  rgo [Nat.mul_div_cancel, mul_pow_div, beAt_mask20, hA, h64', h65', hA0]
  exact return_refusal_at hp'

/- The path is 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- A 64-byte signature: `r`, `s` and `v` from `vs`, written with the hash for ECRECOVER. -/
theorem to_call64 (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg A : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hA : beAt message.data (m + 134) 20 = A)
    {p size : Nat} (hsize : 128 ≤ size) (hg : 300 ≤ gas) :
    HoareGA fork (Known CODE message 1307 (verifiesStack 64 20 i s a m dg c t sigLen sd hash keyLen)
      size [(64, wordBytes (w p))] gas state substate rd)
      (Known CODE message 1710 (1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 ::
          callRest 64 A i s a m dg c t sigLen sd hash keyLen p) size
        (facts64 message.data (a + 3 + sd) dg) (gas - 277) state substate rd) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hAb : A < 2 ^ 160 := hA ▸ beAt20_lt message.data (m + 134)
  unfold verifiesStack headStack
  rgountil 1710 [Nat.mul_div_cancel, mul_pow_div, beAt_mask20, hA]
  refine Triple.of_imp fun evm h => ?_
  simp (disch := (first | omega | exact beAt32_lt _ _)) only [loadWord_eq, w_toNat, add_w, and_w,
    shr_w, beAt_mask20, hA, mul_pow_div] at h
  unfold callRest headStack facts64
  rw [show 32 + (a + (3 + sd)) = a + 3 + sd + 32 by omega, show a + (3 + sd) = a + 3 + sd by omega,
    and_low255, Nat.add_comm 27, show a + 67 = a + 3 + 64 by omega] at h
  simp only [Nat.add_assoc] at h ⊢
  exact h

/- The path is 60 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- A 65-byte signature: `r` and `s` copied, `v` its last byte, written with the hash for
ECRECOVER. -/
theorem to_call65 (hfork : .shapella ≤ fork)
    {gas i s a m c t sigLen sd hash keyLen dg A : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hA : beAt message.data (m + 134) 20 = A)
    {p size : Nat} (hsize : 128 ≤ size) (hg : 300 ≤ gas) :
    HoareGA fork (Known CODE message 1307 (verifiesStack 65 20 i s a m dg c t sigLen sd hash keyLen)
      size [(64, wordBytes (w p))] gas state substate rd)
      (Known CODE message 1710 (1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 ::
          callRest 65 A i s a m dg c t sigLen sd hash keyLen p) size
        (facts65 message.data (a + 3 + sd) dg) (gas - 263) state substate rd) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _⟩ := hb
  have hAb : A < 2 ^ 160 := hA ▸ beAt20_lt message.data (m + 134)
  unfold verifiesStack headStack
  rgountil 1710 [Nat.mul_div_cancel, mul_pow_div, beAt_mask20, hA]
  refine Triple.of_imp fun evm h => ?_
  simp (disch := (first | omega | exact beAt32_lt _ _)) only [loadWord_eq, w_toNat, add_w, and_w,
    shr_w, beAt_mask20, hA, mul_pow_div, getByte_zero_w] at h
  unfold callRest headStack facts65
  rw [show a + (3 + sd) + 64 = a + 3 + sd + 64 by omega, show a + (3 + sd) = a + 3 + sd by omega,
    show a + 68 = a + 3 + 65 by omega] at h
  simp only [Nat.add_assoc] at h ⊢
  exact h

end CompositeKeyVerifier.Recover
