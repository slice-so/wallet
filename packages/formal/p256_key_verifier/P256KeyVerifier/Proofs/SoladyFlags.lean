import P256KeyVerifier.Proofs.SoladyType

/-!
# User presence and verification

The low byte of the word at offset 33 carries both authenticator flags when the
authenticator data has at least 33 bytes. Shorter inputs fail regardless of that word.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {rd : ByteArray} {size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}

variable {h x y r s L T : Nat} {a t : ByteArray}

local macro "walk_to " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    gstep))

def soladyOk (a t : ByteArray) : Bool :=
  decide (32 < a.size ∧ (byteAtOrZero a 32).toNat &&& 5 = 5) && quoted t

private theorem flags_test {M : ByteArray} {v : U256}
    (hn : a.size + t.size < 2 ^ 31)
    (hv : Holds M (authAt t.size + 33) (wordBytes v))
    (ha : Holds M (authAt t.size + 32) a) :
    bitwiseAnd (bitwiseAnd (w (boolNat (quoted t))) (greaterThan (w a.size) (w 32)))
      (equal (bitwiseAnd v (w 5)) (w 5)) = w (boolNat (soladyOk a t)) := by
  rw [greaterThan_w (by omega) (by decide)]
  unfold soladyOk
  by_cases hl : 32 < a.size
  · have he := low_read (n := 1) (i := 32) hv ha (by decide) (by omega) (by omega)
    rw [beAt_one] at he
    have hm : v.toNat &&& 5 = (byteAtOrZero a 32).toNat &&& 5 := by
      rw [← he, show 256 ^ 1 = 2 ^ 8 by decide, ← Nat.and_two_pow_sub_one_eq_mod,
        Nat.and_assoc]
      rfl
    have hw : bitwiseAnd v (w 5) = w ((byteAtOrZero a 32).toNat &&& 5) := by
      conv => lhs; arg 1; rw [show v = w v.toNat by simp [w]]
      rw [and_w v.isLt (by decide), hm]
    have hb : (byteAtOrZero a 32).toNat &&& 5 ≤ 5 := Nat.and_le_right
    rw [hw, equal_w (by omega) (by decide), ite_eq_left hl]
    by_cases hq : (byteAtOrZero a 32).toNat &&& 5 = 5 <;>
      simp only [hl, hq, true_and, decide_true, decide_false, ite_true, ite_false] <;>
      cases quoted t <;> rfl
  · rw [ite_eq_right hl]
    simp [hl, bitwiseAnd, boolNat, w]

-- The flag word may extend beyond the end of the authenticator data.
set_option maxHeartbeats 2100000 in
/-- Combine the authenticator flags with the client data checks. -/
theorem solady_flags (_hfork : .fusaka ≤ fork) (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 24 ≤ 1024) (hs : soladyFmp a.size t.size + 107 ≤ size)
    (hg : 82 ≤ g) :
    HoareGA fork (Known CODE message 0xcc4 (checkedStack x y a.size t.size (quoted t) rest)
      size (soladyCore h r s a t) g state substate rd)
      (Known CODE message 0xce4
        (w a.size :: checkedStack x y a.size t.size (soladyOk a t) rest)
        size (soladyCore h r s a t) (g - 82) state substate rd) := by
  have hf : soladyFmp a.size t.size + 108 < 2 ^ 32 := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded
    omega
  have hb : structAt a.size t.size + 192 < 2 ^ 32 := by unfold soladyFmp at hf; omega
  have ha : authAt t.size + 65 ≤ structAt a.size t.size := by
    unfold structAt challengeAt passkeyFmp; omega
  unfold checkedStack
  gstep
  refine Triple.seq (mload_wGA (word := w (authAt t.size)) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by left) (by omega)) ?_
  refine Triple.seq (mload_wGA (word := w a.size) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by simp [soladyCore]) (by omega)) ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  walk_to 3285
  refine Triple.seq (mload_wGA (word := w (authAt t.size)) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by left) (by omega)) ?_
  gstep
  rw [add_w]
  refine Triple.seq (mload_insideGA (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by unfold soladyFmp at hs; omega) (by omega)) ?_
  refine Triple.exists_pre fun v => ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  walk_to 3300
  refine Triple.of_imp fun e hk => ?_
  have he := flags_test hn (hk.2.2.2 _ List.mem_cons_self)
    (hk.2.2.2 (authAt t.size + 32, a) (by simp [soladyCore]))
  rw [← he]
  exact Known.weaken_facts hk (fun _ hm => List.mem_cons_of_mem _ hm)

end P256KeyVerifier
