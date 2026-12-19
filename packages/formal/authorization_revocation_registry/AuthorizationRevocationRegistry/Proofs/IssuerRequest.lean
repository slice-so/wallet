import AuthorizationRevocationRegistry.Proofs.IssuerInvalid
import BytecodeLogic.PrecompileCall
import BytecodeLogic.Layout

/-! # The unpadded ERC-1271 request and its output word -/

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

variable {g issuer id hash off len : Nat} {sig : ByteArray}

/-- The retained output pointer, left-aligned selector and return addresses. -/
def issuerContractRest (issuer id hash off len : Nat) :=
  w 582 :: w (ERC1271_MAGIC * 2 ^ 224) :: w 546 :: 0 :: w len :: w off :: w hash ::
    w issuer :: w 0x507 :: 0 :: issuerTail issuer id hash off len

/-- The copy expands the memory only by the bytes beyond the fixed header. -/
def issuerCopyGas (n : Nat) := 141 + (3 + 3 * wordCount n + growth 672 (646 + n)) + 21

-- The header stores overlap at the selector, leaving only its first four bytes.
set_option maxHeartbeats 2000000 in
/-- The contract branch writes the exact request, retaining the offset word under the output. -/
theorem issuerRequest (hf : .shapella ≤ fork) {sz : Nat} (hc : w sz ≠ 0)
    (hh : hash < 2 ^ 256) (hd : message.data.size < 2 ^ 32)
    (hb : off + sig.size ≤ message.data.size) (he : slice message.data off (off + sig.size) = sig)
    (hg : issuerCopyGas sig.size ≤ g) :
    HoareGA fork (Known CODE message 0x4f7 (w sz :: 0 :: issuerTail issuer id hash off sig.size)
      576 [(64, wordBytes 546#256)] g state substate .empty)
      (Known CODE message 0x70b
        (w issuer :: w 546 :: w (100 + sig.size) :: w 582 :: w 32 ::
          issuerContractRest issuer id hash off sig.size)
        (memSize 672 (646 + sig.size))
        [(546, isValidSignatureCalldata hash sig), (582, wordBytes (w 64)), (64, wordBytes (w 546))]
        (g - issuerCopyGas sig.size) state substate .empty) := by
  unfold issuerTail issuerCopyGas at *
  have test : isZero (w sz) = 0 := ite_eq_right hc
  issuerUntil 1793 [test]
  have prefixBytes : memoryReadBytes (wordBytes
      0x1626ba7e00000000000000000000000000000000000000000000000000000000#256) 0 4 =
      beBytes 4 ERC1271_MAGIC := by decide
  rw [prefixBytes]
  refine Triple.seq (append_calldataGA (start := 646) (by decide) (by omega) (by omega)
    (by decide) ?_ hb he (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega)) ?_
  · intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl | rfl | rfl <;> simp [size_wordBytes, size_beBytes]
  have gasLeft : 21 ≤ g - 141 - (3 + 3 * wordCount sig.size + growth 672 (646 + sig.size)) :=
    by omega
  generalize fuelEq : g - 141 - (3 + 3 * wordCount sig.size + growth 672 (646 + sig.size)) = fuel
    at gasLeft ⊢
  gstep; gstep; gstep; gstep; gstep; gstep; gstep
  refine Triple.of_imp fun e h => ?_
  rw [show add (w sig.size) 100#256 = w (100 + sig.size) by
        rw [show 100#256 = w 100 by rfl, add_w, Nat.add_comm],
      wordBytes_w hh, wordBytes_w (by omega : sig.size < 2 ^ 256),
      show wordBytes 64#256 = word 64 from wordBytes_w (n := 64) (by decide)] at h
  have a := h.join (start := 546) (first := beBytes 4 ERC1271_MAGIC) (second := word hash)
    (by simp) (by simp [size_beBytes])
  have b := a.join (start := 546) (first := beBytes 4 ERC1271_MAGIC ++ word hash)
    (second := word 64) (by simp) (by simp [size_beBytes, size_word])
  have c := b.join (start := 546) (first := beBytes 4 ERC1271_MAGIC ++ word hash ++ word 64)
    (second := word sig.size) (by simp) (by simp [size_beBytes, size_word])
  have d := c.join (start := 546) (first := beBytes 4 ERC1271_MAGIC ++ word hash ++ word 64 ++
    word sig.size) (second := sig) (by simp) (by simp [size_beBytes, size_word])
  unfold issuerContractRest issuerTail
  have gasEq : fuel - 21 = g - (141 + (3 + (3 * wordCount sig.size +
      (growth 672 (646 + sig.size) + 21)))) := by omega
  simp only [wordCount, ceil32] at gasEq
  rw [gasEq] at d
  refine d.mono ?_
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact List.mem_cons_self ..
  rcases List.mem_cons.mp hq with rfl | hq
  · rw [wordBytes_w (by decide : 64 < 2 ^ 256)]
    simp
  rw [List.mem_singleton.mp hq]
  simp [w]

end AuthorizationRevocationRegistry
