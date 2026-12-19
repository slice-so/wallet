import P256KeyVerifier.Proofs.SoladyPrefix
import BytecodeLogic.Reads

/-!
# Comparing challenges

The byte following the challenge matters only for a nonempty tail.
The two hashes have identical inputs, so their equality needs no assumption on Keccak.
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

def quoted (t : ByteArray) : Bool := decide (0 < t.size ∧ byteAtOrZero t 0 = 0x22)

private theorem quote_test {M : ByteArray} {v : U256}
    (hn : t.size < 2 ^ 31)
    (hv : Holds M (CLIENT_DATA_AT + 32 + 79) (wordBytes v))
    (hc : Holds M (CLIENT_DATA_AT + 32) (clientData h t)) :
    bitwiseAnd (equal (getByte 0 v) 34#256) (lessThan (w 79) (w (79 + t.size))) =
      w (boolNat (quoted t)) := by
  rw [lessThan_w (by decide) (by omega)]
  by_cases ht : 0 < t.size
  · have hb := hc.right
    rw [ByteArray.size_append, solady_encoded_size, show CLIENT_DATA_PREFIX.size = 36 from rfl]
      at hb
    have hh := peek_high (n := 1) (k := 31) (i := 0) hv hb rfl rfl ht
    rw [beAt_one] at hh
    have he : getByte 0 v = w (byteAtOrZero t 0).toNat := by
      conv => lhs; arg 2; rw [show v = w v.toNat by simp [w]]
      rw [getByte_zero_w v.isLt]
      exact congrArg w hh
    have hl := (byteAtOrZero t 0).toNat_lt
    rw [he, ite_eq_left (by omega), equal_w (by omega) (by decide)]
    by_cases hq : byteAtOrZero t 0 = 0x22
    · simp only [hq, quoted, ht, and_self, decide_true]
      rfl
    · have hne : (byteAtOrZero t 0).toNat ≠ 34 := fun h => hq (UInt8.toNat_inj.mp h)
      simp only [hne, ite_false, quoted, hq, and_false, decide_false]
      rfl
  · rw [ite_eq_right (by omega)]
    simp [bitwiseAnd, quoted, ht, boolNat, w]

-- The hash instructions read through two facts with a common byte string.
set_option maxHeartbeats 2300000 in
/-- Check the quote and compare both 56-byte challenges. -/
theorem solady_compare (hfork : .fusaka ≤ fork) (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 24 ≤ 1024) (hs : soladyFmp a.size t.size + 107 ≤ size)
    (hg : 161 ≤ g) :
    HoareGA fork (Known CODE message 0xc62 (soladyCheckStack x y a.size t.size rest)
      size (soladyCompare h r s a t) g state substate rd)
      (Known CODE message 0xc80
        (w (boolNat (quoted t)) :: soladyCheckStack x y a.size t.size rest)
        size (soladyCore h r s a t) (g - 161) state substate rd) := by
  have hf : soladyFmp a.size t.size + 108 < 2 ^ 32 := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded
    omega
  have hi : CLIENT_DATA_AT + 32 + 79 + 32 ≤ size := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt padded at hs
    omega
  unfold soladyCheckStack soladyCompare
  walk_to 3182
  refine Triple.seq (mload_insideGA (p := CLIENT_DATA_AT + 32 + 79) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hi (by omega)) ?_
  refine Triple.exists_pre fun v => ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  walk_to 3192
  rw [add_w (soladyFmp a.size t.size) 19]
  refine Triple.seq (keccak256_knownGA (bytes := challengeBytes h)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; right; left) (challenge_size h)
    (by change 42 ≤ g - 59; omega)) ?_
  rw [show keccak256Cost (w 56) = 42 from rfl]
  simp only [Nat.sub_sub, Nat.reduceAdd]
  gstep; gstep; gstep; gstep
  refine Triple.seq (keccak256_knownGA (bytes := challengeBytes h)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; right; left) (challenge_size h)
    (by change 42 ≤ g - 113; omega)) ?_
  rw [show keccak256Cost (w 56) = 42 from rfl]
  simp only [Nat.sub_sub, Nat.reduceAdd]
  gstep; gstep
  rw [show ∀ z : U256, equal z z = 1 by intro z; simp [equal]]
  refine Triple.of_imp fun e hk => ?_
  have hv := hk.2.2.2 _ List.mem_cons_self
  have hc := hk.2.2.2 (CLIENT_DATA_AT + 32, clientData h t) (by simp [soladyCore])
  have he := quote_test (by omega) hv hc
  rw [add_w 56 23, show 56 + 23 = 79 from rfl, he] at hk
  have he' : ∀ b, bitwiseAnd 1 (w (boolNat b)) = w (boolNat b) := by
    intro b; cases b <;> rfl
  rw [he'] at hk
  exact Known.weaken_facts hk (fun _ hm => by right; right; right; exact hm)

end P256KeyVerifier
