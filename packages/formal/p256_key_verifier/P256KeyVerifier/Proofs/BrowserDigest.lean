import P256KeyVerifier.Proofs.Key
import BytecodeLogic.Peek

/-!
# Decoding the browser digest

The successful SHA-256 call returns one word. The decoder advances the free pointer,
loads the digest and runs the public key check.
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

local macro "digest_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

def BROWSER_DIGEST_GAS : Nat := 234 + CURVE_GAS + 69

def browserRest (x y sO h kL kO d r s : Nat) : List U256 :=
  w s :: w r :: 0 :: w y :: w x :: w 64 :: w sO :: w d :: 320#256 ::
    localsStack 1 y x 64 sO h kL kO

-- The decoder and curve check branch into two distinct continuations.
set_option maxHeartbeats 4000000 in
/-- Decode the SHA-256 output and either refuse the key or enter signature verification. -/
theorem browser_digest (hfork : .fusaka ≤ fork) {out signature : ByteArray}
    (hx : x < 2 ^ 256) (hy : y < 2 ^ 256) (hsO : sO < 2 ^ 64)
    (hsig : slice message.data sO (sO + 64) = signature) (hout : out.size = 32)
    (hg : BROWSER_DIGEST_GAS ≤ g) :
    HoareGA fork (Known CODE message 0x106
      (1#256 :: 224#256 :: 2#256 :: 320#256 :: localsStack 1 y x 64 sO h kL kO)
      size [(192, out), (64, wordBytes (w 192))] g state substate out)
      (fun e => ∃ g', g - BROWSER_DIGEST_GAS ≤ g' ∧
        ((curve x y = false ∧ Known CODE message 0x140
          (w 0 :: localsStack 1 y x 64 sO h kL kO) size [(64, wordBytes (w 224))]
          g' state substate out e) ∨
        (curve x y = true ∧ Known CODE message 0x7a3
          (w y :: w x :: w (beAt signature 32 32) :: w (beAt signature 0 32) ::
            w (beAt out 0 32) :: 827#256 :: browserRest x y sO h kL kO (beAt out 0 32)
              (beAt signature 0 32) (beAt signature 32 32))
          size [(64, wordBytes (w 224))] g' state substate out e))) := by
  intro e hk
  have hm : 96 ≤ size := by
    have ht := (hk.2.2.2 (64, wordBytes (w 192)) (by right; left)).1
    rw [size_wordBytes, hk.2.1] at ht
    exact ht
  revert hk e
  unfold BROWSER_DIGEST_GAS at hg ⊢
  unfold browserRest localsStack argsStack
  digest_until 895
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  rw [hout]
  digest_until 297
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by exact hm) (by omega)) ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  digest_until 3999
  refine Triple.seq (mload_wGA (p := 192) (word := w (beAt out 0 32)) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [peek_word hout]; right; left) (by omega)) ?_
  refine Triple.seq keep_first ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  digest_until 895
  refine Triple.seq (curve_block (ret := 861) hfork hx hy (.inr rfl)
    (by simp) (by omega)) ?_
  refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
  cases curve x y
  · digest_until 320
    exact Triple.of_imp fun _ hk => ⟨_, by omega, .inl ⟨trivial, hk⟩⟩
  · digest_until 1955
    rw [← hsig, beAt_slice (by omega), beAt_slice (by omega)]
    cnorm []
    exact Triple.of_imp fun _ hk => ⟨_, by omega, .inr ⟨trivial, hk⟩⟩

/-- The allocated digest leaves room both for signature verification and for the result. -/
theorem browser_memory (hs : size ≤ memoryTop 64) :
    Below 224 [(64, wordBytes (w 224))] ∧
      FreeMemory (memoryTop 64) size [(64, wordBytes (w 224))] ∧
      FreeMemory (memoryTop 64) (memSize size (224 + 160)) [(64, wordBytes (w 224))] := by
  refine ⟨⟨by left, ?_⟩, ⟨224, by decide, by decide, hs, rfl⟩,
    ⟨224, by decide, by decide, memSize_le hs (by decide), rfl⟩⟩
  intro q hq
  exact .inl (List.mem_singleton.mp hq)

end P256KeyVerifier
