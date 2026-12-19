import P256KeyVerifier.Proofs.Steps
import BytecodeLogic.CalldataWords

/-!
# From the start of the frame to the body of `verify`

A call with no value, the selector of `verify` and call data whose head and lengths are in bounds
runs the dispatcher and the ABI decoder of `verify(bytes,bytes32,bytes)`, and enters the body of
`verify` (at `0x75`) with the lengths and the offsets of `signature` and `key`, the hash, the
return address `0x40` and the selector on the stack. Memory then holds only the free memory
pointer, `0x80`.

`entry` takes the words that the decoder reads, in the form the code computes their offsets; `kp`
and `sp` are the sizes of the tails of `key` and `signature` without their length words.
`entry_verify` is the same run for the call data `verifyCalldata key hash signature`. Both are
triples over steps monotone in gas, so that they give a run with enough gas and, by
`BytecodeLogic`'s `any_known`, a run from any gas.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/- The run is 199 steps, each normalized by `simp`: past the default budget of heartbeats. -/
set_option maxHeartbeats 4000000 in
theorem entry (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    {keyLen sigLen kp sp hash : Nat}
    (hsel : beAt message.data 0 32 / 2 ^ 224 = VERIFY_SELECTOR)
    (h4 : beAt message.data 4 32 = 0x60) (h36 : beAt message.data 36 32 = hash)
    (h68 : beAt message.data 68 32 = 0x80 + kp) (h100 : beAt message.data 100 32 = keyLen)
    (hsl : beAt message.data (4 + (128 + kp)) 32 = sigLen)
    (hcds : message.data.size = 0xa4 + kp + sp)
    (hkp : keyLen ≤ kp) (hsp : sigLen ≤ sp) (hk : kp < 2 ^ 62) (hs : sp < 2 ^ 62)
    (hg : 660 ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Known CODE message 0x75 [w sigLen, w (4 + (128 + (kp + 32))), w hash, w keyLen, w 132,
        64#256, w 38458136] 96 [(64, wordBytes 128#256)] (gas - 660) state substate .empty) := by
  -- `2 ^ 224` as the numeral that the steps leave.
  have hsel' : beAt message.data 0 32 /
      26959946667150639794667015087019630673637144422540572481103610249216 = 0x024ad318 := hsel
  gstep; gstep; gstep; gstep; gstep; gstep
  rw [hv]
  ggoto [h4, h36, h68, h100, hsl, hcds, hsel']

/-- `entry` for the call data `verifyCalldata key hash signature`: the stack at the body of
`verify` holds the length of `signature`, the offset of its bytes (`sdOf key`), the hash, the
length of `key` and the offset of its bytes (`132`). -/
theorem entry_verify (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature) (hh : hash < 2 ^ 256)
    (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61) (hg : 660 ≤ gas) :
    HoareGA fork (Known CODE message 0 [] 0 [] gas state substate .empty)
      (Known CODE message 0x75 [w signature.size, w (sdOf key), w hash, w key.size, w 132,
        64#256, w 38458136] 96 [(64, wordBytes 128#256)] (gas - 660) state substate .empty) := by
  obtain ⟨hsel, h4, h36, h68, h100, hsl, hcds⟩ := verifyCalldata_words hdata hh hk hs
  have hkp := padded_lt key.size
  have hsp := padded_lt signature.size
  exact entry hfork hv hsel h4 h36 h68 h100 hsl hcds (le_padded _) (le_padded _)
    (by omega) (by omega) hg

end P256KeyVerifier
