import CompositeKeyVerifier.Proofs.Steps

/-!
# From the start of the frame to `_verify`

A call with no value, the selector of `verify` and call data whose head and lengths are in bounds
runs the dispatcher and the ABI decoder of `verify(bytes,bytes32,bytes)`, and enters `_verify`
(at `0xdb`) with the offsets and the lengths of `key` and `signature` and the hash on the stack.
Memory then holds only the free memory pointer, `0x80`.

The hypotheses are the words that the decoder reads, in the form the code computes their offsets.
`kp` and `sp` are the sizes of the tails of `key` and `signature` without their length words.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/- The run is 130 steps, each normalized by `simp`: past the default budget of heartbeats. -/
set_option maxHeartbeats 2000000 in
theorem entry (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    {keyLen sigLen kp sp hash : Nat}
    (hsel : beAt message.data 0 32 / 2 ^ 224 = VERIFY_SELECTOR)
    (h4 : beAt message.data 4 32 = 0x60) (h36 : beAt message.data 36 32 = hash)
    (h68 : beAt message.data 68 32 = 0x80 + kp) (h100 : beAt message.data 100 32 = keyLen)
    (hsl : beAt message.data (4 + (128 + kp)) 32 = sigLen)
    (hcds : message.data.size = 0xa4 + kp + sp)
    (hkp : keyLen ≤ kp) (hsp : sigLen ≤ sp) (hk : kp < 2 ^ 62) (hs : sp < 2 ^ 62)
    (hg : 1000 ≤ gas) :
    Hoare fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Known CODE message 219 [w sigLen, w (4 + (128 + (kp + 32))), w hash, w keyLen, w 132,
        131#256, 0, w sigLen, w (4 + (128 + (kp + 32))), w hash, w keyLen, w 132, 64#256, w 38458136]
        96 [(64, wordBytes 128#256)] (gas - 692) state substate .empty) := by
  have hsel' : beAt message.data 0 32 / 26959946667150639794667015087019630673637144422540572481103610249216
      = 0x024ad318 := hsel
  cstep; cstep; cstep; cstep; cstep; cstep
  rw [hv]
  goto [h4, h36, h68, h100, hsl, hcds, hsel']

end CompositeKeyVerifier
