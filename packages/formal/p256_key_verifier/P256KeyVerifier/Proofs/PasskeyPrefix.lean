import P256KeyVerifier.Proofs.Copies

/-!
# The prefix and challenge at the first Base64 call

The code copies the literal and packs the hash in consecutive allocations.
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

/-- Memory at the first Base64 call. -/
def prefixFacts (h : Nat) : List (Nat × ByteArray) :=
  [(64, wordBytes (w 288)), (128, word 36 ++ CLIENT_DATA_PREFIX), (224, word 32 ++ word h)]

/-- Bound for the prefix and hash allocations, excluding memory growth. -/
def PREFIX_GAS : Nat := 200

-- The two allocations step through the literal copy and the packed word encoder.
set_option maxHeartbeats 2400000 in
/-- The two inputs to the client data encoder at the call of Base64. -/
theorem passkey_prefix (hfork : .fusaka ≤ fork) {y x sL sO h endAt g : Nat} {rest : List U256}
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hh : h < 2 ^ 256) (hroom : rest.length + 20 ≤ 1024)
    (hg : PREFIX_GAS + growth 96 288 ≤ g) :
    HoareGA fork
      (Known CODE message 0x220
        (w endAt :: 0 :: w y :: w x :: w sL :: w sO :: w h :: rest)
        96 [(64, wordBytes (w 128))] g state substate rd)
      (fun e => ∃ g', g - PREFIX_GAS - growth 96 288 ≤ g' ∧
        Known CODE message 0x4db
          (1#256 :: 1#256 :: w 224 :: w 615 :: w 128 :: 0 :: w endAt :: 0 ::
            w y :: w x :: w sL :: w sO :: w h :: rest)
          288 (prefixFacts h) g' state substate rd e) := by
  have gas : growth 96 288 = 18 := by decide
  unfold PREFIX_GAS at hg ⊢
  rw [gas] at hg ⊢
  layout_until 0x230
  cnorm []
  refine Triple.seq (mstore_wGA (p := 128) (by decide) (by layout_code) (by layout_code)
    (by change 3 + 6 ≤ _; omega)) ?_
  rw [show memSize 96 (128 + 32) = 160 by decide, show growth 96 (128 + 32) = 6 by decide]
  layout_until 0x23a
  cnorm []
  refine Triple.seq (prefix_copy (dst := 160) (by decide) (by
    change 9 + 6 ≤ _; omega)) ?_
  rw [show memSize 160 (160 + 36) = 224 by decide, show growth 160 (160 + 36) = 6 by decide]
  layout_until 0x24a
  cnorm []
  refine Triple.seq (mstore_wGA (p := 256) (by decide) (by layout_code) (by layout_code)
    (by change 3 + 6 ≤ _; omega)) ?_
  rw [show memSize 224 (256 + 32) = 288 by decide, show growth 224 (256 + 32) = 6 by decide]
  have plen : CLIENT_DATA_PREFIX.size = 36 := by decide
  layout_until 0x25b
  cnorm [plen, decide_true, List.cons_append, List.nil_append]
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code) (by decide) (by omega)) ?_
  rw [w_toNat (by decide : 224 < 2 ^ 256)]
  layout_until 0x25f
  refine Triple.seq (mstore_inGA (by layout_code) (by layout_code) (by decide) (by omega)) ?_
  layout_until 0x4db

  refine Triple.of_imp fun e ⟨hat, hsz, hm, hall⟩ => ⟨_, ?_, hat, hsz, hm, ?_⟩
  · omega
  · change HoldsAll e.memory [(64, wordBytes (w 288)), (224, wordBytes (w 32)),
      (256, wordBytes (w h)), (160, CLIENT_DATA_PREFIX), (128, wordBytes 36#256)] at hall
    simp only [prefixFacts, HoldsAll, List.forall_mem_cons, List.not_mem_nil, false_imp_iff,
      imp_true_iff, and_true] at hall ⊢
    obtain ⟨fp, len, hash, lit, plen⟩ := hall
    rw [wordBytes_w hh] at hash
    rw [wordBytes_w (by decide : 32 < 2 ^ 256)] at len
    exact ⟨fp, plen.append lit, len.append hash⟩

end P256KeyVerifier
