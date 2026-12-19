import AuthorizationRevocationRegistry.Proofs.IssuerRequest

/-! # The signature checker accepts only a successful call returning the full magic word -/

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

variable {g issuer id hash off len size : Nat} {out : ByteArray} {ok : Bool} {ans : U256}

private theorem issuerCopied {memory : ByteArray} (hz : Holds memory 582 (wordBytes (w 64)))
    (h : loadWord (memoryWrite memory 582 (out.extract 0 (min 32 out.size))) 582 32 =
      w (ERC1271_MAGIC * 2 ^ 224)) :
    32 ≤ out.size ∧ out.extract 0 32 = word (ERC1271_MAGIC * 2 ^ 224) := by
  have hm := hz.1
  rw [size_wordBytes] at hm
  have fit : 582 + (out.extract 0 (min 32 out.size)).size ≤ memory.size := by
    simp only [ByteArray.size_extract]; omega
  have hw := congrArg wordBytes h
  rw [wordBytes_loadWord_eq_bufferBytes, ← memoryReadBytes_eq_bufferBytes
    (by rw [size_memoryWrite fit]; exact hm), wordBytes_w (by decide)] at hw
  by_cases hs : 32 ≤ out.size
  · rw [Nat.min_eq_left hs] at hw fit
    have hh := (holds_memoryWrite fit).2
    rw [show (out.extract 0 32).size = 32 by simp; omega] at hh
    exact ⟨hs, hh.symm.trans hw⟩
  · have last := congrArg (fun bytes => EthLib.Base.byteAtOrZero bytes 31) hw
    have old := congrArg (fun bytes => EthLib.Base.byteAtOrZero bytes 31) hz.2
    simp only [size_wordBytes, byteAtOrZero_memoryReadBytes hm, Nat.reduceLT, ite_true] at old
    simp only [byteAtOrZero_memoryReadBytes (by rw [size_memoryWrite fit]; exact hm),
      Nat.reduceLT, ite_true, byteAtOrZero_memoryWrite fit] at last
    rw [ite_eq_right (by simp only [ByteArray.size_extract]; omega), old] at last
    exact absurd last (by decide)

private def issuerAnswer (ok : Bool) (ans : U256) :=
  bitwiseAnd (equal (w (ERC1271_MAGIC * 2 ^ 224)) ans) (if ok then 1 else 0)

private theorem issuerAnswerBad (bad : ¬(ok = true ∧ ans = w (ERC1271_MAGIC * 2 ^ 224))) :
    issuerAnswer ok ans = 0 := by
  cases ok
  · simp [issuerAnswer, bitwiseAnd]
  · have ne : w (ERC1271_MAGIC * 2 ^ 224) ≠ ans := fun h => bad ⟨rfl, h.symm⟩
    simp [issuerAnswer, equal, ne, bitwiseAnd]

-- The subroutine returns twice before testing the combined success bit.
set_option maxHeartbeats 1500000 in
private theorem issuerRejected (hf : .shapella ≤ fork) (hm : 672 ≤ size)
    (bad : ¬(ok = true ∧ ans = w (ERC1271_MAGIC * 2 ^ 224))) (hg : 300 ≤ g) :
    HoareGA fork (Known CODE message 0x70d
      ((if ok then 1 else 0) :: issuerContractRest issuer id hash off len)
      size [(582, wordBytes ans), (64, wordBytes (w 546))] g state substate out) Failed := by
  unfold issuerContractRest issuerTail
  issuerUntil 1811 []
  have h := issuerAnswerBad bad
  unfold issuerAnswer at h
  rw [h]
  issuerUntil 1203 []
  refine Triple.seq (Triple.of_imp fun _ h => h.mono
    (fewer := [(64, wordBytes (w 546))]) (by simp)) ?_
  have grow : growth size (546 + 32) = 0 := by
    simp [growth, memSize_of_le (by omega : 546 + 32 ≤ size)]
  exact issuerRevert (p := 546) hf (by decide) (by decide) (by rw [grow]; omega)

-- The success path returns through the same two subroutines.
set_option maxHeartbeats 1200000 in
private theorem issuerAccepted (hg : 98 ≤ g) :
    HoareGA fork (Known CODE message 0x70d
      (1 :: issuerContractRest issuer id hash off len)
      size [(582, wordBytes (w (ERC1271_MAGIC * 2 ^ 224))), (64, wordBytes (w 546))]
      g state substate out)
      (Known CODE message 0x4bf
        [w hash, w len, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        size [(64, wordBytes (w 546))] (g - 98) state substate out) := by
  unfold issuerContractRest issuerTail
  issuerUntil 1215 []
  exact Triple.of_imp fun _ h => h.mono (by simp)

-- The call relates two memory frames and reconstructs the full message witness.
set_option maxHeartbeats 800000 in
/-- The contract issuer accepts the precise request and contributes no logs. -/
theorem issuerContractSafe (hf : .shapella ≤ fork) {bound sz : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets Runs runner)
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat} {start : TransactionState} {sig : ByteArray}
    (reads : ReadsAs state start) (hc : w sz ≠ 0) (hh : hash < 2 ^ 256)
    (hd : message.data.size < 2 ^ 32) (hb : off + sig.size ≤ message.data.size)
    (he : slice message.data off (off + sig.size) = sig)
    (post : ∀ (gas size : Nat) (st : TransactionState) (ss : Substate) (rd : ByteArray) next,
      ReadsAs st start → ss.logs = substate.logs → 96 ≤ size →
      ContractAccepting message start issuer (isValidSignatureCalldata hash sig) →
      Known CODE message 0x4bf
        [w hash, w sig.size, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        size [(64, wordBytes (w 546))] gas st ss rd next → Safe bound runner Q next)
    (hk : Known CODE message 0x4f7 (w sz :: 0 :: issuerTail issuer id hash off sig.size)
      576 [(64, wordBytes (w 546))] g state substate .empty e) : Safe bound runner Q e := by
  refine Safe.of_known (extra := issuerCopyGas sig.size) hk
    (issuerRequest hf hc hh hd hb he (by omega)) ?_
  intro n a ha
  have room := le_memSize 672 (646 + sig.size)
  have fit := le_memSize' 672 (646 + sig.size)
  have lim := memSize_le (size := 672) (e := 646 + sig.size) (b := 2 ^ 33)
    (by decide) (by omega)
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by unfold issuerContractRest issuerTail; evm_room) ?_ ha
  intro G gas b h
  have old := h.2.2.2 _ (show (582, wordBytes (w 64)) ∈ _ from by right; left)
  refine wordCall_safe (kept := [(64, wordBytes (w 546))])
    (D := isValidSignatureCalldata hash sig) (off := 582) (p := 546) (len := 100 + sig.size)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hf meets (by omega) (by omega) (by omega) (by left)
    (by simp [isValidSignatureCalldata, size_beBytes, size_word])
    (by intro q hq; rw [List.mem_singleton.mp hq]; simp [size_wordBytes]) reads ?_ h
  rintro next ⟨left, st, ss, rd, flag, hn, same, logs, mem, answer⟩
  by_cases good : flag = true ∧ loadWord next.memory 582 32 = w (ERC1271_MAGIC * 2 ^ 224)
  · obtain ⟨rfl, wordEq⟩ := good
    rw [wordEq] at hn
    rw [mem] at wordEq
    obtain ⟨full, magic⟩ := issuerCopied old wordEq
    rcases answer with ⟨hfalse, -⟩ | ⟨msg, entry, sub, child, vm, r, ran, ok, outEq⟩
    · cases hfalse
    have accept : ContractAccepting message start issuer (isValidSignatureCalldata hash sig) :=
      ⟨msg, entry, sub, child, vm, r, ran, Option.isNone_iff_eq_none.mp ok,
        by rw [outEq]; exact full, by rw [outEq]; exact magic⟩
    exact Safe.of_known (extra := 98) hn (issuerAccepted (by omega))
      (fun _ _ h' => post _ _ _ _ _ _ same (logs rfl) (by omega) accept h')
  · exact Safe.of_any (any_of (cost := 300) (R := Failed) (fun _ _ h => h)
      (fun _ hg => issuerRejected hf room good hg)) (fun _ h => Safe.of_failed h) ⟨_, hn⟩

end AuthorizationRevocationRegistry
