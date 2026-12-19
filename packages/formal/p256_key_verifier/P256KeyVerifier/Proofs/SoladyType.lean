import P256KeyVerifier.Proofs.SoladyCompare

/-!
# The response type

The fixed prefix determines the response type and the two indices satisfy their bounds.
The encoder's length word is restored before the authenticator check.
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

private theorem type_read {M : ByteArray} {v : U256}
    (hv : Holds M (CLIENT_DATA_AT + 33) (wordBytes v))
    (hc : Holds M (CLIENT_DATA_AT + 32) (clientData h t)) :
    bitwiseShr 88#256 v = w 0x2274797065223a22776562617574686e2e67657422 := by
  unfold clientData at hc
  have he := peek_high (n := 21) (k := 11) (i := 1) hv hc.left.left rfl rfl (by decide)
  conv => lhs; arg 2; rw [show v = w v.toNat by simp [w]]
  rw [shr_w 88 (by decide) v.isLt]
  exact congrArg w (he.trans (by decide))

def checkedStack (x y L T : Nat) (ok : Bool) (rest : List U256) : List U256 :=
  w (79 + T) :: w (CLIENT_DATA_AT + 32) :: w (soladyFmp L T) :: 0 :: w (boolNat ok) ::
    w y :: w x :: w (structAt L T) :: 1#256 :: w (challengeAt L T) :: 2384#256 :: rest

-- The type comparison is followed by a write at the unaligned encoding address.
set_option maxHeartbeats 2000000 in
/-- Check the fixed type and restore the encoded length. -/
theorem solady_type (hfork : .fusaka ≤ fork) (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 24 ≤ 1024) (hs : soladyFmp a.size t.size + 107 ≤ size)
    (hg : 91 ≤ g) :
    HoareGA fork (Known CODE message 0xc80
      (w (boolNat (quoted t)) :: soladyCheckStack x y a.size t.size rest)
      size (soladyCore h r s a t) g state substate rd)
      (Known CODE message 0xcc4 (checkedStack x y a.size t.size (quoted t) rest)
        size (soladyCore h r s a t) (g - 91) state substate rd) := by
  have hf : soladyFmp a.size t.size + 108 < 2 ^ 32 := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded
    omega
  have hi : CLIENT_DATA_AT + 33 + 32 ≤ size := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt padded at hs
    omega
  unfold soladyCheckStack checkedStack
  walk_to 3252
  refine Triple.seq (mload_insideGA (p := CLIENT_DATA_AT + 33) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hi (by omega)) ?_
  refine Triple.exists_pre fun v => ?_
  intro e hk
  have he := type_read (v := v) (hk.2.2.2 _ List.mem_cons_self)
    (hk.2.2.2 (CLIENT_DATA_AT + 32, clientData h t) (by simp [soladyCore]))
  have hk' := Known.weaken_facts (facts' := soladyCore h r s a t) hk
    (fun _ hm => List.mem_cons_of_mem _ hm)
  clear hk
  revert hk' e
  simp only [Nat.sub_sub, Nat.reduceAdd]
  walk_to 3264
  rw [he]
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega)
    (by omega)) ?_
  rw [w_toNat (by omega), keep_apart (fun q hq => .inl (solady_apart _ _ _ _ _ q hq))]
  simp only [Nat.sub_sub, Nat.reduceAdd]
  gstep; gstep; gstep
  rw [add_w 20 1, lessThan_w (by decide) (by omega), ite_eq_left (by omega)]
  cases quoted t <;>
    exact Triple.of_imp fun _ hk => Known.weaken_facts hk (fun _ hm => List.mem_cons_of_mem _ hm)

end P256KeyVerifier
