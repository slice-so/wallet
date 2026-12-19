import CompositeKeyVerifier.Proofs.Low
import BytecodeLogic.ByteStrings
import BytecodeLogic.Frames

/-!
# From a valid header to the head of the loop of `_verify`

From the entry of `_verify` (`0xdb`), a key whose header is valid (at least two bytes, a threshold
`t` from `1` to its count `c`) brings the code to the head of the loop over the members (`0x2b0`)
with the digest `digest self hash` on the stack, the first member at byte 2 of the key, no entry
read and nothing signed. The Keccak-256 hashes stay functions of their bytes: the digest that the
code computes is `digest` because the bytes it hashes are the bytes that `digest` hashes.
-/

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

namespace CompositeKeyVerifier

open BytecodeLogic

/-- `ggo` up to program counter `n`. -/
macro "ggountil " n:num " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | gstep | (cnorm [$ls,*]; gstep)))

/-! ## The digest as the bytes it hashes -/

/-- The two bytes `0x1901` that the code reads from the high bytes of a word. -/
theorem prefix_1901 :
    memoryReadBytes
      (wordBytes 11309588061646438093662687302255421419811724423900836950936401294474059186176#256)
      0 2 = beBytes 2 0x1901 := by
  decide

/-- The hash that the code computes from the domain and the approval is `digest`. -/
theorem digest_bytes {p d n v a h s : U256} {hash : Nat}
    (hp : memoryReadBytes (wordBytes p) 0 2 = beBytes 2 0x1901) (hd : d.toNat = DOMAIN_TYPEHASH)
    (hn : n.toNat = NAME_HASH) (hv : v.toNat = VERSION_HASH) (ha : a.toNat = APPROVAL_TYPEHASH)
    (hh : h.toNat = hash) :
    keccak (memoryReadBytes (wordBytes p) 0 2 ++
      (wordBytes (keccak (wordBytes d ++ (wordBytes n ++ (wordBytes v ++ wordBytes s)))) ++
        wordBytes (keccak (wordBytes a ++ wordBytes h)))) = w (digest s.toNat hash) := by
  rw [hp]
  simp only [wordBytes_toNat, hd, hn, hv, ha, hh, digest, ByteArray.append_assoc]
  simp [w]

/-! ## The block -/

/-- The stack at the head of the loop: the index `i` of the next member, the number `s` of
members that signed, the offset `a` of the next entry in the signature, the offset `m` of the
next member in the key, the digest `dg`, then what `_verify` and `verify` keep below. -/
def headStack (i s a m dg c t sigLen sd hash keyLen : Nat) : List U256 :=
  [w i, w s, w a, w m, w dg, w c, w t, 0, w sigLen, w sd, w hash, w keyLen, w 132, 131#256, 0,
    w sigLen, w sd, w hash, w keyLen, w 132, 64#256, w 38458136]

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/- The block is about 200 steps, each normalized by `simp`: past the default budget. -/
set_option maxHeartbeats 2000000 in
theorem to_head (hfork : .shapella ≤ fork) {gas : Nat} {keyLen sd hash sigLen t c : Nat}
    (hk : keyLen < 2 ^ 62) (h2 : 2 ≤ keyLen) (h0 : t ≠ 0) (hct : t ≤ c)
    (ht : beAt message.data 132 32 / 2 ^ 248 = t) (hc : beAt message.data 133 32 / 2 ^ 248 = c)
    (htb : t < 256) (hcb : c < 256) (hh : hash < 2 ^ 256) (hg : 805 ≤ gas) :
    HoareGA fork (Known CODE message 219 [w sigLen, w sd, w hash, w keyLen, w 132,
        131#256, 0, w sigLen, w sd, w hash, w keyLen, w 132, 64#256, w 38458136]
        96 [(64, wordBytes 128#256)] gas state substate .empty)
      (Known CODE message 688
        (headStack 0 0 0 2 (digest message.currentTarget.toU256.toNat hash) c t sigLen sd hash
          keyLen)
        512 [(64, wordBytes 482#256)] (gas - 805) state substate .empty) := by
  have hkl : ¬keyLen < 2 := by omega
  ggountil 688 [hkl, ht, hc, h0, hct]
  refine Triple.of_imp fun evm h => ?_
  rw [digest_bytes prefix_1901 rfl rfl rfl rfl (w_toNat hh)] at h
  exact h.mono (by simp)

end CompositeKeyVerifier
