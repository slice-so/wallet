import BytecodeLogic.Reads
import P256KeyVerifier.Proofs.PasskeyPacked

/-!
# Appending the client data tail

The copy and zero word finish the payload. The encoder records its size and end pointer.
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

/-- The copy, zero word, encoder return and length and pointer stores. -/
def TAIL_GAS (n : Nat) : Nat := 150 + 3 * wordCount n

-- The zero word and pointer update retain the adjacent parts of the client data.
set_option maxHeartbeats 2600000 in
/-- The packed client data ends at the length word of the authenticator. -/
theorem passkey_tail (hfork : .fusaka ≤ fork) {size g off h : Nat} {t : ByteArray}
    {rest : List U256} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hb : (base64url (word h)).size = 43) (ht : t.size < 2 ^ 31)
    (ho : off < 2 ^ 256) (hd : off + t.size ≤ message.data.size)
    (he : slice message.data off (off + t.size) = t) (hs : 507 ≤ size)
    (hroom : rest.length + 16 ≤ 1024) (hg : TAIL_GAS t.size + growth size (539 + t.size) ≤ g) :
    HoareGA fork
      (Known CODE message 0x1085
        (w 507 :: 0 :: w 428 :: w t.size :: w off :: w 288 :: w 128 :: 646#256 :: rest)
        size [(64, wordBytes (w 396)), (428, CLIENT_DATA_PREFIX ++ base64url (word h))]
        g state substate rd)
      (fun e => ∃ g', g - TAIL_GAS t.size - growth size (539 + t.size) ≤ g' ∧
        Known CODE message 0x2b5 (w CLIENT_DATA_AT :: rest) (memSize size (539 + t.size))
          [(64, wordBytes (w (authAt t.size))), (CLIENT_DATA_AT, word (79 + t.size) ++
            clientData h t)] g' state substate rd e) := by
  intro evm hk
  have hm := hk.2.2.1
  have hc := growth_add (a := 507 + t.size) (b := 539 + t.size) hm (by omega)
  have hp : (CLIENT_DATA_PREFIX ++ base64url (word h)).size = 79 := by
    rw [ByteArray.size_append, hb, show CLIENT_DATA_PREFIX.size = 36 by decide]
  have hend : 507 + t.size + 32 = 539 + t.size := by omega
  unfold TAIL_GAS at hg ⊢
  revert hk evm
  iterate 4 gstep
  refine Triple.seq (append_calldataGA (by decide) ho (by omega) hs
    (by simp only [List.forall_mem_cons, size_wordBytes, hp, List.not_mem_nil,
      false_imp_iff, imp_true_iff, and_true]; exact ⟨by decide, by decide⟩)
    hd he (by layout_code) (by layout_code) (by omega)) ?_
  unfold wordCount ceil32 WORD_BYTES at hg ⊢
  iterate 5 gstep
  cnorm [Nat.add_comm t.size 507]
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by rw [hend]; omega)) ?_
  rw [hend, memSize_grow hm (by omega), keep_cons_lo (by omega),
    keep_cons_before (by omega), keep_cons_lo (by rw [hp]; omega), keep_nil']
  have hz := le_memSize' size (539 + t.size)
  layout_until 0x2af
  gstep
  rw [sub_w (by omega) (by omega), add_neg32 (by omega) (by omega),
    show 507 + t.size - 396 - 32 = 79 + t.size by omega]
  gstep
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code)
    (by rw [w_toNat (by decide : 396 < 2 ^ 256)]; omega) (by omega)) ?_
  rw [w_toNat (by decide : 396 < 2 ^ 256), keep_cons_after (by omega),
    keep_cons_hi (by omega), keep_cons_before (by decide), keep_cons_hi (by decide), keep_nil']
  gstep; gstep
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code)
    (by simp only [BitVec.reduceToNat]; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  rw [keep_cons_after (by decide), keep_cons_after (by omega), keep_cons_hi (by omega),
    keep_cons_in (by rw [size_wordBytes]; decide) (by decide) (by rw [size_wordBytes]; decide),
    keep_cons_hi (by decide), keep_nil']
  refine Triple.of_imp fun e ⟨hat, hsz, hm', hall⟩ => ⟨_, ?_, hat, hsz, hm', ?_⟩
  · omega
  · simp only [HoldsAll, List.forall_mem_cons, List.not_mem_nil, false_imp_iff,
      imp_true_iff, and_true] at hall ⊢
    obtain ⟨fp, len, _, tail, data⟩ := hall
    rw [wordBytes_w (by omega)] at len
    exact ⟨fp, len.append (by rw [size_word]; exact data.append (by rw [hp]; exact tail))⟩

end P256KeyVerifier
