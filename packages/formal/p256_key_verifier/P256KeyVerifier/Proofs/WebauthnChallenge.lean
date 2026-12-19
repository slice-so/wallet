import BytecodeLogic.Reads
import P256KeyVerifier.Proofs.WebauthnIndices

/-!
# Packing the WebAuthn challenge

The packed encoder stores the hash and its length, preserving the two input strings.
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

/-- Stack at the struct allocator. -/
def structArgs (m h r s x y t : Nat) (rest : List U256) : List U256 :=
  w y :: w x :: w s :: w r :: 1#256 :: 23#256 :: w CLIENT_DATA_AT :: w (authAt t) ::
    1#256 :: w m :: 1630#256 :: 0 :: w m :: w CLIENT_DATA_AT :: 0 ::
    webArgs h r s x y t rest

/-- The packed challenge, pointer update and argument setup. -/
def CHALLENGE_GAS : Nat := 200

-- The packed encoder returns to the argument setup with an unaligned pointer.
set_option maxHeartbeats 2200000 in
/-- The challenge occupies two words immediately before the struct. -/
theorem webauthn_challenge (hfork : .fusaka ≤ fork) {m h r s x y t size g : Nat}
    {rest : List U256} {fs : List (Nat × ByteArray)} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} (hh : h < 2 ^ 256)
    (hm : 96 ≤ m) (hb : m < 2 ^ 32)
    (hf : ∀ q ∈ fs, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ m)
    (hroom : rest.length + 28 ≤ 1024) (hg : CHALLENGE_GAS + growth size (m + 64) ≤ g) :
    HoareGA fork
      (Known CODE message 0x605 (w CLIENT_DATA_AT :: 0 :: webArgs h r s x y t rest)
        size ((64, wordBytes (w m)) :: fs) g state substate rd)
      (fun e => ∃ g', g - CHALLENGE_GAS - growth size (m + 64) ≤ g' ∧
        Known CODE message 0x916 (structArgs m h r s x y t rest) (memSize size (m + 64))
          ((64, wordBytes (w (m + 64))) :: (m, word 32 ++ word h) :: fs)
          g' state substate rd e) := by
  have keepM (a : Nat) (ha : m ≤ a) : keep a 32 fs = fs :=
    keep_all_apart fun q hq => .inl (Nat.le_trans (hf q hq).2 ha)
  have keep64 : keep 64 32 ((64, wordBytes (w m)) :: fs) = fs := by
    rw [keep_cons_in (by rw [size_wordBytes]; decide) (by decide)
      (by rw [size_wordBytes]; decide)]
    exact keep_all_apart fun q hq => .inr (hf q hq).1
  unfold CHALLENGE_GAS at hg ⊢
  unfold webArgs
  layout_until 0x613
  cnorm [Nat.add_comm 32 m]
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  rw [keep_cons_before (by omega), keepM _ (by omega), Nat.add_assoc m 32 32]
  simp only [Nat.reduceAdd]
  have hmem := le_memSize' size (m + 64)
  layout_until 0x641
  cnorm [Nat.add_comm 32 (m + 32), Nat.add_assoc]
  gstep; gstep
  rw [sub_w (by omega) (by omega), add_neg32 (by omega) (by omega)]
  simp only [show m + 64 - m = 64 by omega, Nat.reduceSub]
  gstep
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code)
    (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega), keep_cons_after (by omega), keep_cons_before (by omega),
    keepM _ (by omega)]
  gstep; gstep
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code)
    (by simp only [BitVec.reduceToNat]; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  rw [keep_cons_after (by omega), keep_cons_after (by omega), keep64]
  layout_until 0x916
  refine Triple.of_imp fun e ⟨hat, hsz, hmod, hall⟩ => ⟨_, ?_, hat, hsz, hmod, ?_⟩
  · omega
  · simp only [HoldsAll, List.forall_mem_cons] at hall ⊢
    obtain ⟨fp, len, hash, other⟩ := hall
    rw [wordBytes_w hh] at hash
    rw [wordBytes_w (by decide : 32 < 2 ^ 256)] at len
    exact ⟨fp, len.append (by rw [size_word]; exact hash), other⟩

end P256KeyVerifier
