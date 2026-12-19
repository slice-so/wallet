import P256KeyVerifier.Proofs.Key
import P256KeyVerifier.Proofs.Copies

/-!
# The 64-byte signature

The browser branch copies the hash into the SHA-256 input, decodes the digest and checks
the public key before passing the two signature words to the verifier.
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

variable {x y sO h kL kO : Nat}

local macro "browser_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

def browserTail (x y sO h kL kO : Nat) : List U256 :=
  224#256 :: 2#256 :: 320#256 :: localsStack 1 y x 64 sO h kL kO

def BROWSER_COPY_GAS : Nat := 134 + PACKED_COPY_GAS 32 + 46

-- The allocation, packed encoder and SHA-256 arguments span three jumps.
set_option maxHeartbeats 3000000 in
/-- Encode the hash and prepare the in-place SHA-256 call. -/
theorem browser_copy (hfork : .fusaka ≤ fork) (hh : h < 2 ^ 256)
    (hg : BROWSER_COPY_GAS + growth 96 256 ≤ g) :
    HoareGA fork (Known CODE message 0xa9 (localsStack 1 y x 64 sO h kL kO) 96
      [(64, wordBytes (w 128))] g state substate rd)
      (Known CODE message 0x104
        (2#256 :: 192#256 :: 32#256 :: 192#256 :: 32#256 :: browserTail x y sO h kL kO)
        256 [(192, word h), (64, wordBytes (w 192))]
        (g - (BROWSER_COPY_GAS + growth 96 256)) state substate rd) := by
  change 263 ≤ g at hg
  unfold browserTail localsStack argsStack
  browser_until 3947
  refine Triple.seq (mstore_wGA (p := 160) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by change 12 ≤ g - 31; omega)) ?_
  rw [keep_cons_before (by decide), keep_nil']
  simp only [show memSize 96 (160 + 32) = 192 from rfl,
    show growth 96 (160 + 32) = 9 from rfl, Nat.reduceAdd, Nat.sub_sub]
  browser_until 3947
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by decide) (by omega)) ?_
  simp only [Nat.reduceAdd, Nat.sub_sub]
  browser_until 240
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by decide) (by omega)) ?_
  simp only [Nat.reduceAdd, Nat.sub_sub]
  browser_until 3947
  refine Triple.seq (Triple.of_imp (Q := Known CODE message 3947
    (w 128 :: w 192 :: w 3750 :: 0 :: w 192 :: w 128 :: 249#256 :: 2#256 :: 320#256 ::
      localsStack 1 y x 64 sO h kL kO)
    192 [(128, word 32 ++ word h), (64, wordBytes (w 192))] (g - 143) state substate rd)
    fun _ hk => ?_) ?_
  · refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
    have hall : HoldsAll _ [(64, wordBytes (w 192)), (128, wordBytes (w 32)),
        (160, wordBytes (w h))] := hk.2.2.2
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl
    · rw [← wordBytes_w (show 32 < 2 ^ 256 by decide), ← wordBytes_w hh]
      exact Holds.append (hall _ (by right; left))
        (by rw [size_wordBytes]; exact hall _ (by right; right; left))
    · exact hall _ (by left)
  refine Triple.seq (packed_copy (src := 128) (dst := 192) (ret := 3750) (bytes := word h)
    hfork (by decide) (by rw [size_word]; decide) (by rw [size_word]; decide)
    (by rw [size_word]; left) (by decide) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
    (by simp [localsStack, argsStack]) (by rw [size_word]; change 74 ≤ g - 143; omega)) ?_
  rw [size_word]
  rw [keep_cons_lo (by rw [ByteArray.size_append, size_word, size_word]; decide),
    keep_cons_before (by decide), keep_nil',
    keep_cons_lo (by rw [ByteArray.size_append, size_word, size_word]; decide),
    keep_cons_before (by decide), keep_nil']
  change Triple _ (Known CODE message 3750
    (w 224 :: 0 :: w 192 :: w 128 :: 249#256 :: 2#256 :: 320#256 ::
      localsStack 1 y x 64 sO h kL kO) 256 _ (g - 143 - 74) state substate rd) _
  unfold localsStack argsStack
  browser_until 260
  exact Triple.of_imp fun _ hk => Known.weaken_facts hk (by simp)

def BROWSER_EXIT_GAS : Nat := 31

/-- Drop the eight locals and return to the outer 64-byte branch. -/
theorem browser_exit {a b d v : U256}
    (hg : BROWSER_EXIT_GAS ≤ g) :
    HoareGA fork (Known CODE message 0x33b
      (v :: a :: b :: 0 :: w y :: w x :: w 64 :: w sO :: d :: 320#256 ::
        localsStack 1 y x 64 sO h kL kO) size facts g state substate rd)
      (Known CODE message 0x140 (v :: localsStack 1 y x 64 sO h kL kO)
        size facts (g - BROWSER_EXIT_GAS) state substate rd) := by
  unfold BROWSER_EXIT_GAS at hg
  unfold localsStack argsStack
  browser_until 320
  exact Triple.of_imp fun _ hk => hk

end P256KeyVerifier
