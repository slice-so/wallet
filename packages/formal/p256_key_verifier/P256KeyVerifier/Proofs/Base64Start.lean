import P256KeyVerifier.Proofs.Base64Loop

/-!
# Base64 allocation and setup

The encoder reads the length and free pointer before writing the alphabet. It saves and
zeroes the word immediately after the input, providing the final zero byte.
-/

namespace P256KeyVerifier

open BytecodeLogic
open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray} {pc size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}


namespace Base64

private def first : U256 :=
  0x4142434445464748494a4b4c4d4e4f505152535455565758595a616263646566#256
private def second : U256 :=
  0x6768696a6b6c6d6e6f707172737475767778797a303132333435363738392d5f#256

private theorem alphabet : wordBytes first ++ wordBytes second = BASE64URL := by decide

def beforeLoad (f d : Nat) (tail : List U256) : List U256 :=
  w (d + 64) :: w (d + 64) :: w (f + 76) :: w (f + 32) :: 44#256 :: 32#256 ::
    w f :: 1#256 :: 1#256 :: w d :: tail

-- The two PUSH32 instructions and the length calculation are closed word computations.
set_option maxHeartbeats 2000000 in
/-- Setup through the duplication of the address of the cached word. -/
theorem start (hfork : .fusaka ≤ fork) {d f : Nat} (hr : rest.length + 14 ≤ 1024)
    (hd : d < 2 ^ 256)
    (hs : 96 ≤ size) (ha : ∀ q ∈ facts, 96 ≤ q.1) (hg : 134 ≤ g) :
    HoareGA fork (Known CODE message 0x4db (1#256 :: 1#256 :: w d :: rest) size
        ((d, wordBytes 32#256) :: (64, wordBytes (w f)) :: facts) g state substate rd)
      (Known CODE message 0x552 (beforeLoad f d rest) size ((31, BASE64URL) :: facts)
        (g - 134) state substate rd) := by
  gstep; gstep; gstep
  refine Triple.seq (mload_wGA (word := 32#256) hd
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    List.mem_cons_self (by omega)) ?_
  gstep; gstep; gstep; gstep
  gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep
  refine Triple.seq (mload_wGA (p := 64) (word := w f) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; left) (by omega)) ?_
  refine Triple.seq (Triple.of_imp fun _ h => Known.weaken_facts (facts' := facts) h
    (fun q hq => by right; right; exact hq)) ?_
  gstep; gstep; gstep; gstep
  refine Triple.seq (mstore_inGA (start := w 31) (value := first)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 31 + 32 ≤ size; omega) (by omega)) ?_
  rw [w_toNat (by decide), keep_apart (by intro q hq; right; have := ha q hq; omega)]
  gstep; gstep; gstep; gstep; gstep; gstep; gstep
  refine Triple.seq (mstore_inGA (start := w 63) (value := second)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 63 + 32 ≤ size; omega) (by omega)) ?_
  rw [w_toNat (by decide), keep_cons_before (by decide),
    keep_apart (by intro q hq; right; have := ha q hq; omega)]
  gstep; gstep; gstep; gstep; gstep; gstep
  gstep; gstep; gstep; gstep; gstep; gstep
  simp only [add_w, Nat.add_comm 32 d, Nat.add_assoc, Nat.reduceAdd]
  refine Triple.of_imp fun e hk => ?_
  have h₁ : Holds e.memory 31 (wordBytes first) := hk.2.2.2 _ (by right; left)
  have h₂ : Holds e.memory 63 (wordBytes second) := hk.2.2.2 _ List.mem_cons_self
  have ht := h₁.append (more := wordBytes second) (by rw [size_wordBytes]; exact h₂)
  rw [alphabet] at ht
  refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact ht
  · exact hk.2.2.2 _ (by right; right; exact hq)

theorem input_eq (h : Nat) :
    input (word h).data.toList = word h ++ (⟨#[0]⟩ : ByteArray) := by
  apply ByteArray.ext
  apply Array.toList_inj.mp
  simp [input]

/-- Saving the next word allows the last input group to read one byte of zero padding. -/
theorem zero (hfork : .fusaka ≤ fork) {h f d : Nat} {x : U256}
    (hr : rest.length + 14 ≤ 1024) (hd : 96 ≤ d) (hu : d + 64 < 2 ^ 256)
    (hs : d + 96 ≤ size) (hg : 8 ≤ g)
    (ha : ∀ q ∈ facts, q.1 + q.2.size ≤ d + 64 ∨ d + 96 ≤ q.1) :
    HoareGA fork (Known CODE message 0x553 (x :: (beforeLoad f d rest).tail) size
        ((d + 32, word h) :: (31, BASE64URL) :: facts) g state substate rd)
      (Known CODE message 0x556 (stack x (d + 64) (f + 76) (f + 32) f d rest) size
        ((d + 32, input (word h).data.toList) :: (31, BASE64URL) :: facts)
        (g - 8) state substate rd) := by
  simp only [beforeLoad, List.tail_cons]
  gstep; gstep
  refine Triple.seq (mstore_inGA (start := w (d + 64))
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat hu]; omega) (by omega)) ?_
  rw [w_toNat hu, keep_apart (by
    intro q hq
    simp only [List.mem_cons] at hq
    rcases hq with rfl | rfl | hq
    · left; simp only [size_word]; omega
    · left; change 31 + 64 ≤ d + 64; omega
    · exact ha q hq)]
  refine Triple.of_imp fun e hk => ?_
  have hw : Holds e.memory (d + 32) (word h) := hk.2.2.2 _ (by right; left)
  have hz : Holds e.memory (d + 64) (wordBytes 0) := hk.2.2.2 _ List.mem_cons_self
  have hp : Holds (wordBytes 0) 0 ⟨#[0]⟩ := by
    refine ⟨by rw [size_wordBytes, size_byte]; decide, ?_⟩
    decide
  rw [input_eq]
  refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact hw.append (more := ⟨#[0]⟩) (by rw [size_word]; exact prefix_hold hz hp)
  · exact hk.2.2.2 _ (by right; right; exact hq)

end Base64
end P256KeyVerifier
