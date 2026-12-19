import CompositeKeyVerifier.Proofs.Steps

/-!
# `_verify` refuses a key with a malformed header

From the entry of `_verify` (`0xdb`), a key of fewer than two bytes, or whose threshold `t` (its
first byte) is `0` or above its count `c` (its second byte), makes `verify` return the word of
refusal, `0xffffffff` in the high four bytes, with no other effect.
-/

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

namespace CompositeKeyVerifier

open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/- Each path is up to 100 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 2000000 in
theorem header_refuses (hfork : .shapella ≤ fork) {gas : Nat}
    {keyLen sd hash sigLen t c : Nat}
    (hk : keyLen < 2 ^ 62) (hbad : keyLen < 2 ∨ t = 0 ∨ c < t)
    (ht : beAt message.data 132 32 / 2 ^ 248 = t) (hc : beAt message.data 133 32 / 2 ^ 248 = c)
    (htb : t < 256) (hcb : c < 256) (hg : 1000 ≤ gas) :
    Spec fork (Known CODE message 219 [w sigLen, w sd, w hash, w keyLen, w 132,
        131#256, 0, w sigLen, w sd, w hash, w keyLen, w 132, 64#256, w 38458136]
        96 [(64, wordBytes 128#256)] gas state substate .empty)
      (fun evm => evm.running = false ∧ evm.error = none ∧ evm.output = resultWord false ∧
        evm.state = state ∧ evm.substate = substate) := by
  by_cases hkl : keyLen < 2
  · go [hkl]
    refine Spec.consequence (return_known (out := wordBytes _) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_fact) (by evm_size)) (fun _ h => h) ?_
    rintro evm ⟨h1, h2, h3, -, h5, h6⟩
    refine ⟨h1, h2, ?_, h5, h6⟩
    rw [h3, wordBytes_w (by decide)]
    rfl
  · have hbad' : t = 0 ∨ c < t := hbad.resolve_left hkl
    go [hkl, ht, hc]
    by_cases h0 : t = 0
    · go [h0, ht, hc]
      refine Spec.consequence (return_known (out := wordBytes _) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
        (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_fact) (by evm_size)) (fun _ h => h) ?_
      rintro evm ⟨h1, h2, h3, -, h5, h6⟩
      refine ⟨h1, h2, ?_, h5, h6⟩
      rw [h3, wordBytes_w (by decide)]
      rfl
    · have hct : c < t := hbad'.resolve_left h0
      go [h0, hct, ht, hc]
      refine Spec.consequence (return_known (out := wordBytes _) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
        (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_fact) (by evm_size)) (fun _ h => h) ?_
      rintro evm ⟨h1, h2, h3, -, h5, h6⟩
      refine ⟨h1, h2, ?_, h5, h6⟩
      rw [h3, wordBytes_w (by decide)]
      rfl

end CompositeKeyVerifier
