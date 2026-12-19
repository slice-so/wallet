import P256KeyVerifier.Proofs.WebauthnReturn
import P256KeyVerifier.Proofs.WebauthnChallenge

/-!
# The six fields of WebAuthnAuth

The allocator writes the struct and calls Solady with its address and the challenge.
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

/-- Stack retained by both WebAuthn frames. -/
def webRest (m h r s x y t : Nat) (rest : List U256) : List U256 :=
  webFrame (w m) [w y, w x, w s, w r, 1#256, 23#256, w CLIENT_DATA_AT,
    w (authAt t), 1#256, w m] ++ webArgs h r s x y t rest

/-- The struct allocation and setup of the call of Solady. -/
def STRUCT_GAS : Nat := 200

-- The six consecutive stores preserve the earlier fields and telescope their expansion costs.
set_option maxHeartbeats 3600000 in
/-- The struct fields follow the order of the Solidity declaration. -/
theorem webauthn_struct (hfork : .fusaka ≤ fork) {m p h r s x y t size g : Nat}
    {rest : List U256} {fs : List (Nat × ByteArray)} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} (hr : r < 2 ^ 256) (hs : s < 2 ^ 256)
    (ht : authAt t < 2 ^ 256) (hm : 96 ≤ p) (hb : p < 2 ^ 32) (hz : 96 ≤ size)
    (hf : ∀ q ∈ fs, 96 ≤ q.1 ∧ q.1 + q.2.size ≤ p)
    (hroom : rest.length + 36 ≤ 1024) (hg : STRUCT_GAS + growth size (p + 192) ≤ g) :
    HoareGA fork
      (Known CODE message 0x916 (structArgs m h r s x y t rest)
        size ((64, wordBytes (w p)) :: fs) g state substate rd)
      (fun e => ∃ g', g - STRUCT_GAS - growth size (p + 192) ≤ g' ∧
        Known CODE message 0xc0d
          (w y :: w x :: w p :: 1#256 :: w m :: 2384#256 :: webRest m h r s x y t rest)
          (memSize size (p + 192))
          ((64, wordBytes (w (p + 192))) ::
            (p, word (authAt t) ++ word CLIENT_DATA_AT ++ word 23 ++ word 1 ++ word r ++
              word s) :: fs) g' state substate rd e) := by
  have keepP (a : Nat) (ha : p ≤ a) : keep a 32 fs = fs :=
    keep_all_apart fun q hq => .inl (Nat.le_trans (hf q hq).2 ha)
  have keep64 : keep 64 32 ((64, wordBytes (w p)) :: fs) = fs := by
    rw [keep_cons_in (by rw [size_wordBytes]; decide) (by decide)
      (by rw [size_wordBytes]; decide)]
    exact keep_all_apart fun q hq => .inr (hf q hq).1
  intro evm hk
  have hmod := hk.2.2.1
  have cost (a b : Nat) (hab : a ≤ b) (hb : b ≤ p + 192) :
      growth size a + growth (memSize size a) b ≤ growth size (p + 192) := by
    rw [growth_add hmod hab]
    have := growth_add hmod hb
    omega
  have hc := growth_add (a := p + 32) (b := p + 192) hmod (by omega)
  revert hk evm
  unfold STRUCT_GAS at hg ⊢
  unfold structArgs webArgs
  layout_until 0x926
  cnorm [Nat.add_comm 192 p]
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code) hz (by omega)) ?_
  simp only [BitVec.reduceToNat, keep64]
  iterate 3 gstep
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by omega)) ?_
  simp (disch := omega) only [keep_cons_before, keepP]
  have hcost1 := cost (p + 32) (p + 64) (by omega) (by omega)
  iterate 4 gstep
  cnorm [Nat.add_comm 32 p, Nat.add_assoc]
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  simp (disch := omega) only [keep_cons_before, keepP, Nat.add_assoc, Nat.reduceAdd]
  rw [memSize_grow hmod (by omega)]
  simp only [Nat.sub_sub]
  rw [show 42 + (3 + (growth size (p + 32) + 12)) +
      (3 + growth (memSize size (p + 32)) (p + 64)) = 60 + growth size (p + 64) by
    have := growth_add (a := p + 32) (b := p + 64) hmod (by omega)
    omega]
  clear hcost1
  have hcost2 := cost (p + 64) (p + 96) (by omega) (by omega)
  iterate 4 gstep
  cnorm [Nat.add_comm 32 (p + 32), Nat.add_assoc]
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  simp (disch := omega) only [keep_cons_before, keepP, Nat.add_assoc, Nat.reduceAdd]
  rw [memSize_grow hmod (by omega)]
  simp only [Nat.sub_sub]
  rw [show 60 + (growth size (p + 64) + 12) +
      (3 + growth (memSize size (p + 64)) (p + 96)) = 75 + growth size (p + 96) by
    have := growth_add (a := p + 64) (b := p + 96) hmod (by omega)
    omega]
  clear hcost2
  have hcost3 := cost (p + 96) (p + 128) (by omega) (by omega)
  iterate 4 gstep
  cnorm [Nat.add_comm 32 (p + 64), Nat.add_assoc]
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  simp (disch := omega) only [keep_cons_before, keepP, Nat.add_assoc, Nat.reduceAdd]
  rw [memSize_grow hmod (by omega)]
  simp only [Nat.sub_sub]
  rw [show 75 + (growth size (p + 96) + 12) +
      (3 + growth (memSize size (p + 96)) (p + 128)) = 90 + growth size (p + 128) by
    have := growth_add (a := p + 96) (b := p + 128) hmod (by omega)
    omega]
  clear hcost3
  have hcost4 := cost (p + 128) (p + 160) (by omega) (by omega)
  iterate 4 gstep
  cnorm [Nat.add_comm 32 (p + 96), Nat.add_assoc]
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  simp (disch := omega) only [keep_cons_before, keepP, Nat.add_assoc, Nat.reduceAdd]
  rw [memSize_grow hmod (by omega)]
  simp only [Nat.sub_sub]
  rw [show 90 + (growth size (p + 128) + 12) +
      (3 + growth (memSize size (p + 128)) (p + 160)) = 105 + growth size (p + 160) by
    have := growth_add (a := p + 128) (b := p + 160) hmod (by omega)
    omega]
  clear hcost4
  have hcost5 := cost (p + 160) (p + 192) (by omega) (by omega)
  iterate 4 gstep
  cnorm [Nat.add_comm 32 (p + 128), Nat.add_assoc]
  refine Triple.seq (mstore_wGA (by omega) (by layout_code) (by layout_code)
    (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  simp (disch := omega) only [keep_cons_before, keepP, Nat.add_assoc, Nat.reduceAdd]
  rw [memSize_grow hmod (by omega)]
  simp only [Nat.sub_sub]
  rw [show 105 + (growth size (p + 160) + 12) +
      (3 + growth (memSize size (p + 160)) (p + 192)) = 120 + growth size (p + 192) by
    have := growth_add (a := p + 160) (b := p + 192) hmod (by omega)
    omega]
  clear hcost5
  iterate 5 gstep
  refine Triple.of_imp fun e ⟨hat, hsz, hm', hall⟩ => ⟨_, ?_, hat, hsz, hm', ?_⟩
  · omega
  · simp only [HoldsAll, List.forall_mem_cons] at hall ⊢
    obtain ⟨f6, f5, f4, f3, f2, f1, fp, other⟩ := hall
    rw [wordBytes_w ht] at f1
    rw [wordBytes_w (by decide : CLIENT_DATA_AT < 2 ^ 256)] at f2
    rw [wordBytes_w hr] at f5
    rw [wordBytes_w hs] at f6
    refine ⟨fp, ?_, other⟩
    rw [show (23#256) = w 23 from rfl, wordBytes_w (by decide)] at f3
    rw [show (1#256) = w 1 from rfl, wordBytes_w (by decide)] at f4
    have d2 := f1.append (more := word CLIENT_DATA_AT) (by rw [size_word]; exact f2)
    have d3 := d2.append (more := word 23) (by
      simp only [ByteArray.size_append, size_word, Nat.reduceAdd]; exact f3)
    have d4 := d3.append (more := word 1) (by
      simp only [ByteArray.size_append, size_word, Nat.reduceAdd]; exact f4)
    have d5 := d4.append (more := word r) (by
      simp only [ByteArray.size_append, size_word, Nat.reduceAdd]; exact f5)
    have d6 := d5.append (more := word s) (by
      simp only [ByteArray.size_append, size_word, Nat.reduceAdd]; exact f6)
    exact d6


end P256KeyVerifier
