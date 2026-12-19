import BytecodeLogic.Layout
import P256KeyVerifier.Proofs.PasskeyStart
import P256KeyVerifier.Proofs.Copies

/-!
# Concatenating the prefix and Base64 string

The two calls of the packed copy helper leave the tail destination at byte 507.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

local macro "layout_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

local macro "layout_code" : tactic => `(tactic| evm_code [CODE, CODE_NAT, CODE_SIZE])

/-- Only the retained inputs needed by the two copies. -/
def packedInputs (b : ByteArray) : List (Nat × ByteArray) :=
  [(64, wordBytes (w 396)), (288, word 43 ++ b), (128, word 36 ++ CLIENT_DATA_PREFIX)]

/-- Both packed copies and their caller's stack manipulation. -/
def PACKED_GAS : Nat := 220

-- The two helper calls compose across an overlapping zero word.
set_option maxHeartbeats 2200000 in
/-- The two packed copies leave the prefix and 43 characters contiguous. -/
theorem passkey_packed (hfork : .fusaka ≤ fork) {size g off n : Nat} {b : ByteArray}
    {rest : List U256} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hb : b.size = 43) (hroom : rest.length + 20 ≤ 1024)
    (hg : PACKED_GAS + growth size 539 ≤ g) :
    HoareGA fork
      (Known CODE message 0x1071 (w 428 :: w n :: w off :: w 288 :: w 128 :: 646#256 :: rest)
        size (packedInputs b) g state substate rd)
      (fun e => ∃ g', g - PACKED_GAS - growth size 539 ≤ g' ∧
        Known CODE message 0x1085
          (w 507 :: 0 :: w 428 :: w n :: w off :: w 288 :: w 128 :: 646#256 :: rest)
          (memSize size 539) [(64, wordBytes (w 396)), (428, CLIENT_DATA_PREFIX ++ b)]
          g' state substate rd e) := by
  intro evm hk
  have hm := hk.2.2.1
  have hc := growth_add (a := 496) (b := 539) hm (by decide)
  have hp : CLIENT_DATA_PREFIX.size = 36 := by decide
  unfold PACKED_GAS at hg ⊢
  revert hk evm
  layout_until 0xf6b
  refine Triple.seq (packed_copy (src := 128) (dst := 428) (ret := 0x107f)
    (bytes := CLIENT_DATA_PREFIX) hfork (by decide) (by omega) (by omega)
    (by rw [hp]; simp [packedInputs]) (by decide) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
    (by simp only [List.length_cons]; omega)
    (by rw [hp]; change 71 + growth size 496 ≤ _; omega)) ?_
  simp only [hp, Nat.reduceAdd, show PACKED_COPY_GAS 36 = 71 by decide]
  have hkeep (p len : Nat) (h : 428 ≤ p) : keep p len (packedInputs b) = packedInputs b := by
    apply keep_all_apart
    simp only [packedInputs, List.forall_mem_cons, List.not_mem_nil, false_imp_iff,
      imp_true_iff, and_true, size_wordBytes, ByteArray.size_append, size_word, hb, hp]
    exact ⟨.inl (by omega), .inl (by omega), .inl (by omega)⟩
  rw [hkeep _ _ (by decide), hkeep _ _ (by decide)]
  intro e he
  have he' := he.mono (fewer := [(428, CLIENT_DATA_PREFIX), (64, wordBytes (w 396)),
    (288, word 43 ++ b)]) (by simp [packedInputs])
  clear he
  revert he' e
  layout_until 0xf6b
  refine Triple.seq (packed_copy (src := 288) (dst := 464) (ret := 0x1085)
    (bytes := b) hfork (by decide) (by omega) (by omega)
    (by rw [hb]; simp) (by decide) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
    (by simp only [List.length_cons]; omega)
    (by rw [hb]; change 71 + growth (memSize size 496) 539 ≤ _; omega)) ?_
  simp only [hb, Nat.reduceAdd, show PACKED_COPY_GAS 43 = 71 by decide]
  rw [memSize_grow hm (by decide)]
  simp (disch := simp only [ByteArray.size_append, size_wordBytes, size_word, hp, hb]; omega)
    only [keep_cons_lo, keep_nil']
  refine Triple.of_imp fun e ⟨hat, hsz, hm', hall⟩ => ⟨_, ?_, hat, hsz, hm', ?_⟩
  · omega
  · simp only [HoldsAll, List.forall_mem_cons, List.not_mem_nil, false_imp_iff,
      imp_true_iff, and_true] at hall ⊢
    obtain ⟨_, enc, lit, fp, _⟩ := hall
    exact ⟨fp, lit.append (by rw [hp]; exact enc)⟩

end P256KeyVerifier
