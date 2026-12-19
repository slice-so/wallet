import BytecodeLogic.Layout
import P256KeyVerifier.Proofs.PasskeyTail

/-!
# Copying the authenticator data

The zero word after the copied bytes can extend memory beyond the free memory pointer.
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

/-- Allocation, copy and trailing zero word. -/
def AUTH_GAS (n : Nat) : Nat := 160 + 3 * wordCount n

-- The allocation keeps the unaligned client data intact across three stores and a copy.
set_option maxHeartbeats 2800000 in
/-- The allocated size rounds the length up, while the zero word starts at the exact end. -/
theorem passkey_auth (hfork : .fusaka ≤ fork) {size g off h : Nat} {a t : ByteArray}
    {rest : List U256} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hc : (clientData h t).size = 79 + t.size) (hn : a.size + t.size < 2 ^ 31)
    (ho : off < 2 ^ 256) (hd : off + a.size ≤ message.data.size)
    (he : slice message.data off (off + a.size) = a) (hs : authAt t.size + 32 ≤ size)
    (hroom : rest.length + 16 ≤ 1024)
    (hg : AUTH_GAS a.size + growth size (authAt t.size + 32 + a.size + 32) ≤ g) :
    HoareGA fork
      (Known CODE message 0x2c7 (w a.size :: w off :: rest)
        size [(64, wordBytes (w (authAt t.size))), (CLIENT_DATA_AT, word (79 + t.size) ++
          clientData h t)] g state substate rd)
      (fun e => ∃ g', g - AUTH_GAS a.size -
          growth size (authAt t.size + 32 + a.size + 32) ≤ g' ∧
        Known CODE message 0x2f6
          (w off :: 0 :: w a.size :: w a.size :: w off :: w (authAt t.size) :: rest)
          (memSize size (authAt t.size + 32 + a.size + 32))
          (passkeyFacts h a t) g' state substate rd e) := by
  intro evm hk
  have hm := hk.2.2.1
  have hgrow := growth_add (a := authAt t.size + 32 + a.size)
    (b := authAt t.size + 32 + a.size + 32) hm (by omega)
  have hp : 96 ≤ authAt t.size := by unfold authAt CLIENT_DATA_AT; omega
  have hb : authAt t.size < 2 ^ 32 := by unfold authAt CLIENT_DATA_AT; omega
  have hdata : CLIENT_DATA_AT + (word (79 + t.size) ++ clientData h t).size =
      authAt t.size := by rw [ByteArray.size_append, size_word, hc]; unfold authAt; omega
  unfold AUTH_GAS at hg ⊢
  revert hk evm
  layout_until 0x2de
  cnorm [Nat.add_comm 31 a.size]
  rw [padded_mul_div (by omega)]
  cnorm [Nat.add_comm (padded a.size) 32]
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code)
    (by simp only [BitVec.reduceToNat]; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  rw [keep_cons_in (by rw [size_wordBytes]; decide) (by decide) (by rw [size_wordBytes]; decide),
    keep_cons_hi (by decide), keep_nil']
  layout_until 0x2e6
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code)
    (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega), keep_cons_before (by omega), keep_cons_lo (by omega), keep_nil']
  layout_until 0x2ef
  cnorm [Nat.add_comm 32 (authAt t.size)]
  refine Triple.seq (append_calldataGA (by omega) ho (by omega) hs
    (by simp only [List.forall_mem_cons, size_wordBytes, List.not_mem_nil,
      false_imp_iff, imp_true_iff, and_true]; exact ⟨by omega, by omega, by omega⟩)
    hd he (by layout_code) (by layout_code) (by omega)) ?_
  unfold wordCount ceil32 WORD_BYTES at hg ⊢
  have hc' := hgrow
  simp only [Nat.add_assoc] at hc' hg ⊢
  iterate 5 gstep
  cnorm [Nat.add_comm a.size (authAt t.size + 32)]
  simp only [← Nat.add_assoc] at hg ⊢
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code) (by omega)) ?_
  rw [memSize_grow hm (by omega), keep_cons_lo (by omega), keep_cons_before (by omega),
    keep_cons_before (by omega), keep_cons_lo (by omega), keep_nil']
  refine Triple.of_imp fun e ⟨hat, hsz, hm', hall⟩ => ⟨_, ?_, hat, hsz, hm', ?_⟩
  · omega
  · simp only [passkeyFacts, HoldsAll, List.forall_mem_cons, List.not_mem_nil, false_imp_iff,
      imp_true_iff, and_true] at hall ⊢
    obtain ⟨_, data, len, fp, client⟩ := hall
    rw [wordBytes_w (by omega)] at len
    unfold passkeyFmp
    exact ⟨fp, client, len.append (by rw [size_word]; exact data)⟩

end P256KeyVerifier
