import BytecodeLogic.Copies
import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Proofs.Shapes

/-!
# The client data prefix and the packed bytes copy helper
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

private theorem prefix_bytes :
    (⟨(bufferRead CODE 0x1142 36).toArray⟩ : ByteArray) = CLIENT_DATA_PREFIX := by
  simp only [bufferRead_eq, CODE, NatCode.byteAtOrZero_ofNat]
  decide +kernel

/-- CODECOPY at 0x23a copies the entire 36-byte prefix and pays for two words. -/
theorem prefix_copy {dst size g : Nat} {rest : List U256} {facts : List (Nat × ByteArray)}
    {state : TransactionState} {substate : Substate} {rd : ByteArray} (hd : dst < 2 ^ 255)
    (hg : 9 + growth size (dst + 36) ≤ g) :
    HoareGA fork
      (Known CODE message 0x23a (w dst :: w 0x1142 :: w 36 :: rest) size facts g state substate rd)
      (Known CODE message 0x23b rest (memSize size (dst + 36))
        ((dst, CLIENT_DATA_PREFIX) :: keep dst 36 facts)
        (g - (9 + growth size (dst + 36))) state substate rd) := by
  rw [← prefix_bytes]
  exact codecopy_wGA (by decide) hd (by decide) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hg

/-- The packed copy costs 65 gas plus three per word, before memory expansion. -/
def PACKED_COPY_GAS (len : Nat) : Nat := 65 + 3 * wordCount len

-- Stepping both sides of MCOPY normalizes the offsets and gas of the final MSTORE.
set_option maxHeartbeats 1200000 in
/-- The helper at 0xf6b copies a length-prefixed byte string and clears the word at its end.
The returned pointer is the start of that zero word. -/
theorem packed_copy (hfork : .fusaka ≤ fork) {src dst ret size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd bytes : ByteArray} (hs : src + 32 < 2 ^ 256) (hd : dst + bytes.size < 2 ^ 255)
    (hn : 0 < bytes.size) (hf : (src, word bytes.size ++ bytes) ∈ facts)
    (hr : ret < 2 ^ 256) (hret : isValidJumpDest (validJumpDestinations CODE) ret = true)
    (hroom : rest.length + 8 ≤ 1024)
    (hg : PACKED_COPY_GAS bytes.size + growth size (dst + bytes.size + 32) ≤ g) :
    HoareGA fork
      (Known CODE message 0xf6b (w src :: w dst :: w ret :: rest) size facts g state substate rd)
      (Known CODE message ret (w (dst + bytes.size) :: rest)
        (memSize size (dst + bytes.size + 32))
        ((dst + bytes.size, wordBytes 0) :: (dst, bytes) ::
          keep (dst + bytes.size) 32 (keep dst bytes.size facts))
        (g - (PACKED_COPY_GAS bytes.size + growth size (dst + bytes.size + 32)))
        state substate rd) := by
  intro evm hk
  have hm := hk.2.2.1
  have hcost := growth_add (a := dst + bytes.size) (b := dst + bytes.size + 32) hm (by omega)
  unfold PACKED_COPY_GAS at hg ⊢
  revert hk evm
  gstep; gstep; gstep
  refine Triple.seq (Triple.consequence
    (mload_wGA (pc := 3950) (code := CODE) (gas := g - 6) (p := src) (word := w bytes.size)
      (message := message) (size := size) (state := state) (substate := substate)
      (returnData := rd) (rest := 0 :: w src :: w dst :: w ret :: rest)
      (facts := (src, wordBytes (w bytes.size)) :: facts) (by omega)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      List.mem_cons_self (by omega)) ?_ (fun _ h => h.mono (fewer := facts)
        fun _ hf' => List.mem_cons_of_mem _ hf')) ?_
  · intro e h
    refine ⟨h.1, h.2.1, h.2.2.1, ?_⟩
    intro q hq
    rcases List.mem_cons.mp hq with rfl | hq
    · rw [wordBytes_w (by omega)]
      exact (Holds.left (h.2.2.2 _ hf))
    · exact h.2.2.2 _ hq
  gstep; gstep; gstep; gstep; gstep
  cnorm []
  refine Triple.seq (mcopy_wGA (bytes := bytes) (by evm_fork) hn (by omega) hs (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    ?_ rfl (by omega)) ?_
  · intro mem hall
    have h : Holds mem src (word bytes.size ++ bytes) := hall _ hf
    simpa only [size_word] using h.right
  simp only [wordCount, ceil32, WORD_BYTES, Nat.add_assoc] at hg hcost ⊢
  gstep; gstep; gstep; gstep; gstep
  cnorm []
  refine Triple.seq (mstore_wGA (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [Nat.add_assoc dst]; omega)) ?_
  rw [keep_cons_lo (by omega), Nat.add_assoc dst bytes.size 32, memSize_grow hm (by omega)]
  gstep; gstep; gstep; gstep; gstep
  refine Triple.seq (Known.of_atGA fun _ => jumpGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega) (by rw [w_toNat hr]; exact hret)) ?_
  rw [w_toNat hr]
  apply Triple.of_imp
  intro e
  apply Eq.mp
  apply congrArg (fun gas => Known CODE message ret (w (dst + bytes.size) :: rest)
    (memSize size (dst + (bytes.size + 32)))
    ((dst + bytes.size, wordBytes 0) :: (dst, bytes) ::
      keep (dst + bytes.size) 32 (keep dst bytes.size facts)) gas state substate rd e)
  omega

/-- For an empty string MCOPY preserves every fact. Only the trailing MSTORE grows memory. -/
theorem packed_copy_empty (hfork : .fusaka ≤ fork) {src dst ret size g : Nat}
    {rest : List U256} {facts : List (Nat × ByteArray)} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} (hs : src < 2 ^ 256) (hd : dst < 2 ^ 255)
    (hf : (src, word 0) ∈ facts) (hr : ret < 2 ^ 256)
    (hret : isValidJumpDest (validJumpDestinations CODE) ret = true)
    (hroom : rest.length + 8 ≤ 1024) (hg : 65 + growth size (dst + 32) ≤ g) :
    HoareGA fork
      (Known CODE message 0xf6b (w src :: w dst :: w ret :: rest) size facts g state substate rd)
      (Known CODE message ret (w dst :: rest) (memSize size (dst + 32))
        ((dst, wordBytes 0) :: keep dst 32 facts)
        (g - (65 + growth size (dst + 32))) state substate rd) := by
  gstep; gstep; gstep
  refine Triple.seq (mload_wGA (word := w 0) hs (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [wordBytes_w (by decide)]; exact hf)
    (by omega)) ?_
  gstep; gstep; gstep; gstep; gstep
  refine Triple.seq (mcopy_zeroGA (by evm_fork) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega)) ?_
  gstep; gstep; gstep; gstep; gstep
  cnorm []
  refine Triple.seq (mstore_wGA hd (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega)) ?_
  gstep; gstep; gstep; gstep; gstep
  refine Triple.seq (Known.of_atGA fun _ => jumpGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega) (by rw [w_toNat hr]; exact hret)) ?_
  rw [w_toNat hr]
  apply Triple.of_imp
  intro e
  apply Eq.mp
  apply congrArg (fun gas => Known CODE message ret (w dst :: rest)
    (memSize size (dst + 32)) ((dst, wordBytes 0) :: keep dst 32 facts) gas state substate rd e)
  omega

end P256KeyVerifier
