import AuthorizationRevocationRegistry.Proofs.RevocationDigest
import AuthorizationRevocationRegistry.Assumptions
import BytecodeLogic.CodeSize
import BytecodeLogic.PrecompileCall

/-! # From the issuer's code size to the four words for ECRECOVER -/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate}

open GasCosts

variable {g issuer id hash off r s v : Nat}

/-- The words below the return value of the signature check. -/
def issuerTail (issuer id hash off len : Nat) : List U256 :=
  [w len, w off, w hash, w issuer, w 0x489, w hash, w len, w off, w id, w issuer,
    w 0x101, w REVOKE_BY_SIG_SELECTOR]

/-- The state before GAS, with the zero word that receives the result and the four input words. -/
def issuerReady (message : Message fork) (state : TransactionState) (substate : Substate)
    (issuer id hash off r s v g : Nat) :=
  Known CODE message 0x5bb
    (1 :: w 578 :: w 128 :: w 546 :: w 32 :: w 706 :: 1 :: 0 :: w v :: w s :: w r :: 0 ::
      issuerTail issuer id hash off 65) 736
    [(578, word hash ++ word v ++ word r ++ word s), (546, wordBytes 0), (64, wordBytes (w 578))]
    g state substate .empty

/-- The masked address at EXTCODESIZE is the decoded issuer. -/
theorem issuerProbe (hf : .shapella ≤ fork) {len : Nat} (hi : issuer < 2 ^ 160) (hg : 12 ≤ g) :
    HoareGA fork (Known CODE message 0x4dd (issuerTail issuer id hash off len)
      576 [(64, wordBytes (w 546))] g state substate .empty)
      (Known CODE message 0x4f6 (w issuer :: 0 :: issuerTail issuer id hash off len)
        576 [(64, wordBytes (w 546))] (g - 12) state substate .empty) := by
  unfold issuerTail
  ggo []
  rw [show bitwiseAnd (w issuer) 1461501637330902918203684832716283019655932542975#256 =
    w issuer from (BitVec.and_comm ..).trans (and_mask160 (Nat.mod_eq_of_lt hi))]
  exact Triple.of_imp fun _ h => h

-- The two values of v take different branches, with the second costing twenty more gas.
set_option maxHeartbeats 2400000 in
/-- The no-code path reads r, s and the high byte of the third word. -/
theorem issuerFields (hf : .shapella ≤ fork)
    (ho : off < 2 ^ 32) (hr : beAt message.data off 32 = r)
    (hs : beAt message.data (off + 32) 32 = s) (hv : beAt message.data (off + 64) 1 = v)
    (hv' : v = 27 ∨ v = 28) (hs' : s ≤ HALF_ORDER) (hg : 171 ≤ g) :
    HoareGA fork (Known CODE message 0x4f7 (0 :: 0 :: issuerTail issuer id hash off 65)
      576 [(64, wordBytes (w 546))] g state substate .empty)
      (Known CODE message 0x57a
        (w v :: w s :: w r :: 0 :: issuerTail issuer id hash off 65)
        576 [(64, wordBytes (w 546))] (g - (if v = 27 then 151 else 171))
        state substate .empty) := by
  unfold issuerTail
  unfold HALF_ORDER at hs'
  have hvb := beAt_div248 message.data (off + 64)
  rcases hv' with rfl | rfl <;>
    ggoto [hr, hs, getByte_zero_w, hvb, hv, isZero_zero, isZero_one,
      Nat.add_comm 32 off, Nat.add_comm 64 off]

-- The input construction normalizes the memory after each of six writes.
set_option maxHeartbeats 1800000 in
/-- The ECRECOVER input is hash, v, r and s. -/
theorem issuerInput (hf : .shapella ≤ fork) (hh : hash < 2 ^ 256)
    (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hv : v < 256) (hg : 178 ≤ g) :
    HoareGA fork (Known CODE message 0x57a
        (w v :: w s :: w r :: 0 :: issuerTail issuer id hash off 65)
      576 [(64, wordBytes 546#256)] g state substate .empty)
      (issuerReady message state substate issuer id hash off r s v (g - 178)) := by
  unfold issuerTail
  ggo []
  refine Triple.of_imp fun e h => ?_
  have hm : bitwiseAnd (w v) 255#256 = w v := by
    rw [show (255#256) = w 255 from rfl, and_w (by omega) (by decide), Nat.and_comm, and_255 hv]
  rw [hm, wordBytes_w hh, wordBytes_w hr, wordBytes_w hs,
    wordBytes_w (by omega : v < 2 ^ 256)] at h
  have a := h.join (start := 578) (first := word hash) (second := word v)
    (by simp) (by simp [size_word])
  have b := a.join (start := 578) (first := word hash ++ word v) (second := word r)
    (by simp) (by simp [size_word])
  have c := b.join (start := 578) (first := word hash ++ word v ++ word r) (second := word s)
    (by simp) (by simp [size_word])
  unfold issuerReady issuerTail
  exact c.mono (by simp [w])

end AuthorizationRevocationRegistry
