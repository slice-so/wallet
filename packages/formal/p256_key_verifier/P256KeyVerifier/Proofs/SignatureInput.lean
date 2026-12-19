import P256KeyVerifier.Proofs.Shapes
import P256KeyVerifier.Proofs.Steps
import BytecodeLogic.Writes

/-!
# Five words for P256VERIFY

The two callers write consecutive words at the free memory pointer, without moving it.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray} {m size g h r s x y : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}

theorem Below.bounds (hm : 128 ≤ m) (hf : Below m facts) :
    ∀ q ∈ facts, 32 ≤ q.1 ∧ q.1 + q.2.size ≤ m := by
  intro q hq
  rcases hf.2 q hq with rfl | hq
  · simp only [size_wordBytes]; omega
  · omega

theorem Below.keep_eq {a : Nat} (hm : 128 ≤ m) (hf : Below m facts)
    (ha : m ≤ a ∨ a = 0) : keep a 32 facts = facts := by
  have hh := Below.bounds hm hf
  clear hf
  induction facts with
  | nil => rfl
  | cons q qs ih =>
    obtain ⟨i, bytes⟩ := q
    have := hh _ (List.mem_cons_self ..)
    simp only at this
    rcases ha with h | h
    · rw [keep_cons_lo (by omega), ih (fun q hq => hh q (List.mem_cons_of_mem _ hq))]
    · rw [keep_cons_hi (by omega), ih (fun q hq => hh q (List.mem_cons_of_mem _ hq))]

theorem p256Input_size : (p256Input h r s x y).size = 160 := by
  simp [p256Input, size_word]

theorem changeGas {pc g' : Nat} {evm : Evm fork Nat}
    (hk : Known CODE message pc rest size facts g state substate rd evm) (he : g = g') :
    Known CODE message pc rest size facts g' state substate rd evm := he ▸ hk

theorem joinInput {pc : Nat} {evm : Evm fork Nat}
    (hk : Known CODE message pc rest size
      ((m + 128, word y) :: (m + 96, word x) :: (m + 64, word s) :: (m + 32, word r) ::
        (m, word h) :: facts) g state substate rd evm) :
    Known CODE message pc rest size ((m, p256Input h r s x y) :: facts) g state substate rd
      evm := by
  have h1 := hk.join (start := m) (first := word h) (second := word r)
    (by simp) (by simp [size_word])
  have h2 := h1.join (start := m) (first := word h ++ word r) (second := word s)
    (by simp) (by simp [size_word])
  have h3 := h2.join (start := m) (first := word h ++ word r ++ word s) (second := word x)
    (by simp) (by simp [size_word])
  have h4 := h3.join (start := m) (first := word h ++ word r ++ word s ++ word x)
    (second := word y) (by simp) (by simp [size_word])
  exact h4.mono (by intro q hq; simp only [p256Input, List.mem_cons] at hq ⊢; grind)

theorem writesCost (hm : size % 32 = 0) (m : Nat) :
    growth size (m + 32) + growth (memSize size (m + 32)) (m + 64) +
      growth (memSize size (m + 64)) (m + 96) + growth (memSize size (m + 96)) (m + 128) +
      growth (memSize size (m + 128)) (m + 160) = growth size (m + 160) := by
  have a := memoryGasCost_mono (le_memSize size (m + 32))
  have b := memoryGasCost_mono (memSize_mono (S := size) (show m + 32 ≤ m + 64 by omega))
  have c := memoryGasCost_mono (memSize_mono (S := size) (show m + 64 ≤ m + 96 by omega))
  have d := memoryGasCost_mono (memSize_mono (S := size) (show m + 96 ≤ m + 128 by omega))
  have e := memoryGasCost_mono (memSize_mono (S := size) (show m + 128 ≤ m + 160 by omega))
  simp (disch := omega) only [growth, memSize_grow hm]
  omega

macro "input_store" : tactic => `(tactic| (
  refine' Triple.seq (mstore_wGA ?hp ?lt ?op ?gas) ?next
  case hp => omega
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case gas => (try simp only [Nat.add_assoc, Nat.reduceAdd]); omega
  simp (disch := omega) only [Nat.add_assoc, Nat.reduceAdd, keep_cons_before,
    Below.keep_eq (by assumption) (by assumption), memSize_grow (by assumption)]))

/- The five stores produce nested gas subtractions and a growing list of facts. -/
set_option maxHeartbeats 3000000 in
/-- The five words of input before the clearing of the output area. -/
theorem signatureWrites (hfork : .fusaka ≤ fork)
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hm : 128 ≤ m) (hm' : m + 160 < 2 ^ 32) (hf : Below m facts)
    (hstack : rest.length ≤ 1013) (hmod : size % 32 = 0)
    (hg : 78 + growth size (m + 160) ≤ g) :
    HoareGA fork (Known CODE message 0x7a3
      (w y :: w x :: w s :: w r :: w h :: 827#256 :: rest) size facts g state substate rd)
      (Known CODE message 0x7c3
        (w m :: 0 :: w y :: w x :: w s :: w r :: w h :: 827#256 :: rest)
        (memSize size (m + 160)) ((m, p256Input h r s x y) :: facts)
        (g - 78 - growth size (m + 160)) state substate rd) := by
  have cost := writesCost hmod m
  iterate 3 gstep
  refine Triple.seq (mload_knownGA (word := w m)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hf.1 (by omega)) ?_
  iterate 2 gstep
  input_store
  iterate 4
    iterate 4 gstep
    cnorm []
    input_store
  simp only [wordBytes_w hh, wordBytes_w hr, wordBytes_w hs, wordBytes_w hx, wordBytes_w hy]
  apply Triple.of_imp
  intro e hk
  exact changeGas (joinInput hk) (by omega)

/-- The input and the cleared output word at the first GAS of verifySignature. -/
theorem signatureInput (hfork : .fusaka ≤ fork)
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hm : 128 ≤ m) (hm' : m + 160 < 2 ^ 32) (hf : Below m facts)
    (hstack : rest.length ≤ 1010) (hmod : size % 32 = 0)
    (hg : 99 + growth size (m + 160) ≤ g) :
    HoareGA fork (Known CODE message 0x7a3
      (w y :: w x :: w s :: w r :: w h :: 827#256 :: rest) size facts g state substate rd)
      (Known CODE message 0x7cf
        (256#256 :: w m :: 160#256 :: 0 :: 32#256 :: w m :: 0 :: w y :: w x :: w s ::
          w r :: w h :: 827#256 :: rest) (memSize size (m + 160))
        ((0, wordBytes 0) :: (m, p256Input h r s x y) :: facts)
        (g - 99 - growth size (m + 160)) state substate rd) := by
  refine Triple.seq (signatureWrites hfork hh hr hs hx hy hm hm' hf (by omega) hmod
    (by omega)) ?_
  iterate 2 gstep
  have top := le_memSize' size (m + 160)
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by simp; omega) (by omega)) ?_
  simp only [show BitVec.toNat (0 : U256) = 0 from rfl, keep_cons_hi (by omega : 0 + 32 ≤ m),
    Below.keep_eq hm hf (.inr rfl)]
  iterate 5 gstep
  apply Triple.of_imp
  intro e hk
  exact changeGas hk (by omega)

end P256KeyVerifier
