import CompositeKeyVerifier.Proofs.EncodeSig
import CompositeKeyVerifier.Proofs.EncodeBytes

/-!
# The length, the free memory pointer, the selector and the call's operands

Back from the encoder at `0x5b9` with the end `q` of the encoding, the code writes the length
`q - (p + 32)` of the call data at `p` and the new free memory pointer `q` at `0x40`, then puts the
selector of `verify` in the first four bytes at `p + 32`, keeping the 28 bytes after them, and
pushes the operands of the STATICCALL up to the GAS before it (`0x6f8`). The call data in memory
from `p + 32` is then `verifyCalldata` of the key, the digest and the signature.
-/

namespace CompositeKeyVerifier.Encode

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The stack below the operands of the STATICCALL: the same words as `callStack` in
`Proofs/VerifierResult.lean`. -/
def callTail (p v N L i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  1036829295478026037710316140930652791116508914853706801996140073055342821376#256 :: 0 ::
    w p :: w v :: 207#256 :: 0 :: w N :: w (a + 3 + sd) :: w dg :: w L :: w (m + 134) ::
    1227#256 :: w (a + 3 + N) :: w (m + 2 + L) :: headStack i s a m dg c t sigLen sd hash keyLen

/-- The `n` bytes of the call data from `o`, as the code copies them. -/
def callBytes (data : ByteArray) (o n : Nat) : ByteArray := ⟨(bufferRead data o n).toArray⟩

theorem size_callBytes (data : ByteArray) (o n : Nat) : (callBytes data o n).size = n :=
  size_bufferRead data o n

/-- The call data that the code sends to the verifier: `verify` of the member from its 21st
byte, the digest and the entry's signature, as read from the call data. -/
def encodedCall (data : ByteArray) (m K dg so N : Nat) : ByteArray :=
  verifyCalldata (callBytes data (m + 154) K) dg (callBytes data so N)

theorem Holds.app {mem B C : ByteArray} {s t : Nat} (h₁ : Holds mem s B) (h₂ : Holds mem t C)
    (ht : s + B.size = t) : Holds mem s (B ++ C) :=
  h₁.append (ht ▸ h₂)

theorem size_last4 : (memoryReadBytes (wordBytes 96#256) 28 4).size = 4 :=
  size_memoryReadBytes (by rw [size_wordBytes]; omega)

theorem sel_or : bitwiseOr
    (1036829295478026037710316140930652791116508914853706801996140073055342821376#256) 0 =
    1036829295478026037710316140930652791116508914853706801996140073055342821376#256 := by
  decide

/-- The ten pieces that the code writes from `p + 32` make the call data. -/
theorem call_holds {mem data : ByteArray} {p e K N dg ko so : Nat} (hdg : dg < 2 ^ 256)
    (hK : K < 2 ^ 64) (hN : N < 2 ^ 64) (he : e = p + 164 + padded K)
    (h1 : Holds mem (p + 32)
      (wordBytes 1036829295478026037710316140930652791116508914853706801996140073055342821376#256))
    (h2 : Holds mem (p + 64) (memoryReadBytes (wordBytes 96#256) 28 4))
    (h3 : Holds mem (p + 68) (wordBytes (w dg)))
    (h4 : Holds mem (p + 100) (wordBytes (w (128 + padded K))))
    (h5 : Holds mem (p + 132) (wordBytes (w K)))
    (h6 : Holds mem (p + 164) (callBytes data ko K))
    (h7 : Holds mem (p + 164 + K) (zeros (padded K - K)))
    (h8 : Holds mem e (wordBytes (w N)))
    (h9 : Holds mem (e + 32) (callBytes data so N))
    (h10 : Holds mem (e + 32 + N) (zeros (padded N - N))) :
    Holds mem (p + 32) (verifyCalldata (callBytes data ko K) dg (callBytes data so N)) := by
  have hc := encoded_eq (callBytes data ko K) (callBytes data so N) dg hdg
    (by rw [size_callBytes]; exact hK) (by rw [size_callBytes]; exact hN)
  simp only [size_callBytes] at hc
  rw [← hc]
  have hpK : K ≤ padded K := by unfold padded; omega
  refine Holds.app (Holds.app (Holds.app (Holds.app (Holds.app (Holds.app (Holds.app
    (Holds.app (Holds.app h1 h2 ?_) h3 ?_) h4 ?_) h5 ?_) h6 ?_) h7 ?_) h8 ?_) h9 ?_) h10 ?_ <;>
    simp only [ByteArray.size_append, size_wordBytes, size_last4, size_callBytes, size_zeros] <;>
    omega

/- About 60 steps, each normalized by `simp`, then the joining of the twelve facts of the call
data: past the default budget. -/
set_option maxHeartbeats 4000000 in
/-- From `0x5b9` to the GAS before the STATICCALL. -/
theorem encode_end (hfork : .shapella ≤ fork)
    {g i s a m c t sigLen sd hash keyLen dg L N p S v e q : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32) (he : e = p + 164 + padded (L - 20))
    (hq : q = e + 32 + padded N) (hS : S % 32 = 0) (hpS : e + 64 + N ≤ S) (hg : 300 ≤ g) :
    HoareGA fork (Known CODE message 1465
      (w q :: belowStack v N L i s a m dg c t sigLen sd hash keyLen)
      S (sigFacts message.data p e N (a + 3 + sd) dg (L - 20) m) g state substate rd)
      (fun evm => ∃ g', g ≤ g' + 300 ∧ Known CODE message 1784
        (w v :: w (p + 32) :: w (q - (p + 32)) :: 0 :: 32#256 ::
          callTail p v N L i s a m dg c t sigLen sd hash keyLen) S
        [(p + 32, encodedCall message.data m (L - 20) dg (a + 3 + sd) N), (64, wordBytes (w q))]
        g' state substate rd evm) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, hdg⟩ := hb
  have he' := he
  unfold padded at he'
  have hq' := hq
  unfold padded at hq'
  unfold belowStack headStack sigFacts keyFacts
  euntil 1517 S [add_neg32]
  rw [sub_w (by omega) (by omega), add_neg32 (by omega) (by omega)]
  cnorm []
  refine mload_sel (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by simp) (by omega) fun X hX => ?_
  simp only [Nat.reduceAdd]
  euntil 1784 S [add_neg32]
  refine Triple.of_imp fun evm h => ?_
  rw [hX, sel_or] at h
  obtain ⟨hat, hsz, _, hall⟩ := h
  simp only [HoldsAll, List.forall_mem_cons, List.not_mem_nil, false_imp_iff, imp_true_iff,
    and_true] at hall
  obtain ⟨f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12⟩ := hall
  rw [show p + 64 - (p + 36) = 28 by omega, show p + 68 - (p + 64) = 4 by omega] at f12
  rw [show add (32#256) (w p) = w (p + 32) by rw [show (32#256) = w 32 from rfl, add_w,
    Nat.add_comm]] at hat
  rename_i g3 _ _ _ _ _ _ _ _ _
  refine ⟨g3 - 53, by omega, ?_⟩
  · refine ⟨?_, by omega, hS, ?_⟩
    · unfold callTail headStack
      simp only [Nat.add_assoc] at hat ⊢
      exact hat
    · simp only [HoldsAll, List.forall_mem_cons, List.not_mem_nil, false_imp_iff, imp_true_iff,
        and_true]
      refine ⟨call_holds (by omega) (by omega) (by omega) he f1 f12 f8 f7 f11 f10
        (by simpa only [Nat.add_assoc] using f9) f6 f5 (by simpa only [Nat.add_assoc] using f4), f2⟩

end CompositeKeyVerifier.Encode
