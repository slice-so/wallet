import AuthorizationRevocationRegistry.Proofs.SigDecode
import BytecodeLogic.ByteStrings

/-! # The decoder on the canonical encoding of revokeBySig -/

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

variable {issuer id : Nat} {signature : ByteArray}

/-- The fixed head and length word put the first signature byte at 132. -/
theorem sigDecodeCanonical (hf : .shapella ≤ fork) {g : Nat}
    (hd : message.data = revokeBySigCalldata issuer id signature)
    (hi : issuer < 2 ^ 160) (hj : id < 2 ^ 256) (hs : signature.size < 2 ^ 31)
    (hg : 348 ≤ g) :
    HoareGA fork (Known CODE message 0xee [w REVOKE_BY_SIG_SELECTOR] 96
      [(64, wordBytes (w 128))] g state substate .empty)
      (Known CODE message 0x329
        [w signature.size, w 132, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        96 [(64, wordBytes (w 128))] (g - 348) state substate .empty) := by
  have hn : message.data.size = 132 + padded signature.size := by
    rw [hd, revokeBySigCalldata]
    sz
  have hpad := padded_lt signature.size
  have hle := le_padded signature.size
  refine sigDecode (off := 96) hf (by omega) (by omega) ?_ ?_ ?_ ?_ hi (by omega) hg
  · rw [hd, revokeBySigCalldata, beAt_append_left (by sz), beAt_append_left (by sz),
      beAt_append_left (by sz), beAt_append_right (by sz), size_beBytes]
    exact (beAt_word issuer).trans (Nat.mod_eq_of_lt (by omega))
  · rw [hd, revokeBySigCalldata, beAt_append_left (by sz), beAt_append_left (by sz),
      beAt_append_right (by sz), ByteArray.size_append, size_beBytes, size_word]
    exact (beAt_word id).trans (Nat.mod_eq_of_lt hj)
  · rw [hd, revokeBySigCalldata, beAt_append_left (by sz), beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self,
      beAt_word]
  · rw [hd, revokeBySigCalldata, beAt_append_right (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self,
      encodeBytes]
    rw [beAt_append_left (by sz), beAt_append_left (by sz), beAt_word, Nat.mod_eq_of_lt (by omega)]

/-- A read within the encoded bytes gives the corresponding read of the signature. -/
theorem sigReadCanonical {j k : Nat}
    (hd : message.data = revokeBySigCalldata issuer id signature)
    (h : j + k ≤ signature.size) :
    beAt message.data (132 + j) k = beAt signature j k := by
  rw [hd, revokeBySigCalldata, encodeBytes, beAt_append_right (by sz)]
  simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd]
  rw [beAt_append_left (by sz), beAt_append_right (by sz), size_word,
    show 132 + j - 100 - 32 = j by omega]

end AuthorizationRevocationRegistry
