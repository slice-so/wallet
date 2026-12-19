import CompositeKeyVerifier.Proofs.Refusal
import CompositeKeyVerifier.Proofs.Loop
import BytecodeLogic.Frames

/-!
# The code before the loop of `_verify`, at any gas

`entry` and `header_refuses` hold from frames with enough gas; `entryGA` and `header_refusesGA`
are the same runs over steps monotone in gas, and `any_of` (`BytecodeLogic/Frames.lean`) turns
such a run into one from a frame with any gas, which reaches the end of the run or stops with an
error. `before_loop` puts the
dispatcher, the decoder and the header together, from the start of a call of
`verify(key, hash, signature)`: a frame with any gas reaches the return of refusal when the
header is malformed, the head of the loop with the digest when it is valid, or stops with an
error.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/-! ## Any gas -/

theorem Returned.of_addGas {b : Bool} {k : Nat} {evm : Evm fork Nat}
    (h : Returned state substate b (addGas k evm)) : Returned state substate b evm := h

/-! ## The blocks over steps monotone in gas -/

/- The run is 130 steps, each normalized by `simp`: past the default budget of heartbeats. -/
set_option maxHeartbeats 2000000 in
/-- `entry` over steps monotone in gas. -/
theorem entryGA (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    {keyLen sigLen kp sp hash : Nat}
    (hsel : beAt message.data 0 32 / 2 ^ 224 = VERIFY_SELECTOR)
    (h4 : beAt message.data 4 32 = 0x60) (h36 : beAt message.data 36 32 = hash)
    (h68 : beAt message.data 68 32 = 0x80 + kp) (h100 : beAt message.data 100 32 = keyLen)
    (hsl : beAt message.data (4 + (128 + kp)) 32 = sigLen)
    (hcds : message.data.size = 0xa4 + kp + sp)
    (hkp : keyLen ≤ kp) (hsp : sigLen ≤ sp) (hk : kp < 2 ^ 62) (hs : sp < 2 ^ 62)
    (hg : 1000 ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Known CODE message 219 [w sigLen, w (4 + (128 + (kp + 32))), w hash, w keyLen, w 132,
        131#256, 0, w sigLen, w (4 + (128 + (kp + 32))), w hash, w keyLen, w 132, 64#256, w 38458136]
        96 [(64, wordBytes 128#256)] (gas - 692) state substate .empty) := by
  have hsel' : beAt message.data 0 32 / 26959946667150639794667015087019630673637144422540572481103610249216
      = 0x024ad318 := hsel
  gstep; gstep; gstep; gstep; gstep; gstep
  rw [hv]
  ggoto [h4, h36, h68, h100, hsl, hcds, hsel']

/- Each path is up to 100 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 2000000 in
/-- `header_refuses` over steps monotone in gas. -/
theorem header_refusesGA (hfork : .shapella ≤ fork) {gas : Nat}
    {keyLen sd hash sigLen t c : Nat}
    (hk : keyLen < 2 ^ 62) (hbad : keyLen < 2 ∨ t = 0 ∨ c < t)
    (ht : beAt message.data 132 32 / 2 ^ 248 = t) (hc : beAt message.data 133 32 / 2 ^ 248 = c)
    (htb : t < 256) (hcb : c < 256) (hg : 1000 ≤ gas) :
    HoareGA fork (Known CODE message 219 [w sigLen, w sd, w hash, w keyLen, w 132,
        131#256, 0, w sigLen, w sd, w hash, w keyLen, w 132, 64#256, w 38458136]
        96 [(64, wordBytes 128#256)] gas state substate .empty)
      (Returned state substate false) := by
  by_cases hkl : keyLen < 2
  · ggo [hkl]
    refine Triple.consequence (return_knownGA (out := wordBytes _)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_fact) (by evm_size)) (fun _ h => h) ?_
    rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
    refine ⟨h1, h2, ?_, h5, h6⟩
    rw [h3, wordBytes_w (by decide)]
    rfl
  · have hbad' : t = 0 ∨ c < t := hbad.resolve_left hkl
    ggo [hkl, ht, hc]
    by_cases h0 : t = 0
    · ggo [h0, ht, hc]
      refine Triple.consequence (return_knownGA (out := wordBytes _)
        (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
        (by evm_fact) (by evm_size)) (fun _ h => h) ?_
      rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
      refine ⟨h1, h2, ?_, h5, h6⟩
      rw [h3, wordBytes_w (by decide)]
      rfl
    · have hct : c < t := hbad'.resolve_left h0
      ggo [h0, hct, ht, hc]
      refine Triple.consequence (return_knownGA (out := wordBytes _)
        (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
        (by evm_fact) (by evm_size)) (fun _ h => h) ?_
      rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
      refine ⟨h1, h2, ?_, h5, h6⟩
      rw [h3, wordBytes_w (by decide)]
      rfl

end CompositeKeyVerifier
