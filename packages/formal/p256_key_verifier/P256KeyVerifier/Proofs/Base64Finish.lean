import P256KeyVerifier.Proofs.Base64Loop

/-!
# Base64 restore and return

The temporary word is restored before allocation finishes. Both padding stores start at
the last character, so the final extent is one byte below the new free pointer.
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

def ending (f d : Nat) (tail : List U256) : List U256 :=
  w (f + 76) :: w (f + 76) :: 44#256 :: 32#256 :: w f :: 1#256 :: 1#256 :: w (d + 33) :: tail

/-- Writing back the saved word preserves the output and the other saved bytes. -/
theorem restore {d f : Nat} {x : U256} {b : ByteArray} {M : ByteArray}
    (hd : d + 64 ≤ f) (hf : f + 108 < 2 ^ 32) (hs : f + 104 ≤ size) (hg : 6 ≤ g) :
    HoareGA fork (Known CODE message 0x599
        (stack x (d + 64) (f + 76) (f + 76) f (d + 33) rest) size
        ((f + 32, b) :: savedBytes M 96 f (d + 64)) g state substate rd)
      (Known CODE message 0x59b (ending f d rest) size
        ((d + 64, wordBytes x) :: (f + 32, b) :: savedBytes M 96 f (d + 64))
        (g - 6) state substate rd) := by
  unfold stack
  gstep
  have hw := w_toNat (n := d + 64) (by omega)
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [hw]; omega) (by omega)) ?_
  rw [hw, keep_cons_hi (by omega), keep_apart (fun _ h => (saved_bounds h).2.2)]
  exact Triple.of_imp fun _ h => h

-- The two padding writes use the same address computed by different stack expressions.
set_option maxHeartbeats 2000000 in
/-- Finish the allocation, truncate the output, store its length and jump to the caller. -/
theorem finish (hfork : .fusaka ≤ fork) {d f ret : Nat} {b : ByteArray}
    (hr : rest.length + 15 ≤ 1024) (hret : ret = 0x267 ∨ ret = 0xc1c ∨ ret = 0x68b)
    (hf : f + 108 < 2 ^ 32) (hlo : 96 ≤ f) (hs : f + 104 ≤ size)
    (hb : b.size = 43) (ha : ∀ q ∈ facts, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ f)
    (hg : 127 + growth size (f + 107) ≤ g) :
    HoareGA fork (Known CODE message 0x59b (ending f d (w ret :: rest)) size
        ((f + 32, b) :: facts) g state substate rd)
      (Known CODE message ret (w f :: rest) (memSize size (f + 107))
        ((64, wordBytes (w (f + 108))) :: (f, word 43 ++ b) :: facts)
        (g - (127 + growth size (f + 107))) state substate rd) := by
  unfold ending
  gstep; gstep; gstep
  rw [add_w, show 32 + (f + 76) = f + 108 by omega]
  refine Triple.seq (mstore_inGA (start := w 64)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 64 + 32 ≤ size; omega) (by omega)) ?_
  rw [w_toNat (by decide), keep_cons_hi (by omega),
    keep_apart (by intro q hq; exact Or.inr (ha q hq).1)]
  gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep
  gstep; gstep; gstep
  rw [sub_w (by omega) (by omega), show f + 76 - 1 = f + 75 by omega]
  refine Triple.seq (mstore_wGA (p := f + 75) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [show f + 75 + 32 = f + 107 by omega]; omega)) ?_
  rw [show f + 75 + 32 = f + 107 by omega]
  have hkeep := keep_apart (s := f + 75) (n := 32) (fun q hq =>
    Or.inl (Nat.le_trans (ha q hq).2 (Nat.le_add_right f 75)))
  rw [keep_cons_before (by omega), keep_cons_lo (by omega), hkeep]
  gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep
  rw [sub_w (by omega) (by omega), show f + 76 - 1 = f + 75 by omega]
  have hsz := le_memSize' size (f + 107)
  refine Triple.seq (mstore_inGA (start := w (f + 75))
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega), keep_cons_in (by rw [size_wordBytes]; decide) (by omega)
      (by rw [size_wordBytes]; omega),
    keep_cons_before (by omega), keep_cons_lo (by omega), hkeep]
  gstep; gstep; gstep
  refine Triple.seq (mstore_inGA (start := w f)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega), keep_cons_hi (by omega), keep_cons_before (by omega),
    keep_cons_hi (by omega), keep_apart (fun q hq => Or.inl (ha q hq).2)]
  gstep; gstep; gstep; gstep; gstep; gstep; gstep
  rcases hret with rfl | rfl | rfl <;> gstep
  all_goals
    rw [show 52 + (3 + (growth size (f + 107) + 72)) = 127 + growth size (f + 107) by omega]
    refine Triple.of_imp fun e hk => ?_
    have hw : Holds e.memory f (wordBytes (w 43)) := hk.2.2.2 _ List.mem_cons_self
    rw [wordBytes_w (by decide)] at hw
    have ho : Holds e.memory (f + 32) b := hk.2.2.2 _ (by right; right; right; left)
    refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
    intro q hq
    simp only [List.mem_cons] at hq
    rcases hq with rfl | rfl | hq
    · exact hk.2.2.2 _ (by right; right; left)
    · exact hw.append (more := b) (by rw [size_word]; exact ho)
    · exact hk.2.2.2 _ (by right; right; right; right; exact hq)

end Base64
end P256KeyVerifier
