import WeightedValidator.Lifecycle
import WeightedValidator.Proofs.ConfigEntry
import WeightedValidator.Proofs.ConfigSteps

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}


private theorem lifecycleWords {sel : Nat} {b : ByteArray} (hs : sel < 2 ^ 32) (hb : b.size < 2 ^ 61)
    (hd : message.data = beBytes 4 sel ++ word 32 ++ encodeBytes b) :
    beAt message.data 0 32 / 2 ^ 224 = sel ∧ beAt message.data 4 32 = 32 ∧
    beAt message.data 36 32 = b.size ∧ message.data.size = 68 + padded b.size := by
  have high := beAt_div message.data 0 4 28
  rw [hd] at high ⊢
  simp only [Nat.reduceAdd, Nat.reducePow] at high ⊢
  refine ⟨?_, ?_, ?_, ?_⟩
  · rw [high, beAt_append_left (by sz), beAt_append_left (by sz), beAt_beBytes, Nat.mod_eq_of_lt hs]
  · rw [beAt_append_left (by sz), beAt_append_right (by sz), size_beBytes, Nat.sub_self,
      beAt_word]
  · rw [beAt_append_right (by sz)]
    unfold encodeBytes
    rw [beAt_append_left (by sz), beAt_append_left (by sz)]
    simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd, Nat.sub_self,
      beAt_word, Nat.mod_eq_of_lt (show b.size < 2 ^ 256 by omega)]
  · simp only [ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
    omega

-- Dispatch and dynamic bytes bounds span the selector tree and the ABI helper.
set_option maxHeartbeats 2700000 in
theorem uninstallEntry (hf : .shapella ≤ fork)
    {b : ByteArray} (hb : b.size < 2 ^ 61) (hd : message.data = uninstallData b) (hg : 1500 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (fun e => ∃ g, gas - 1500 ≤ g ∧ Known (codeWith imm) message 0x17de
        [w b.size, w 68, w 0x13a, w 0x8a91b0e3] 96 [(64, wordBytes 128#256)] g s ss .empty e) := by
  obtain ⟨sel, off, len, size⟩ := lifecycleWords (sel := 0x8a91b0e3) (by decide) hb hd
  simp only [Nat.reducePow] at sel
  have := padded_lt b.size
  have := le_padded b.size
  cfg_dispatch 0x17de [sel, off, len, size]
  exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

-- Dispatch and dynamic bytes bounds span the selector tree and the ABI helper.
set_option maxHeartbeats 2700000 in
theorem installEntry (hf : .shapella ≤ fork)
    {b : ByteArray} (hb : b.size < 2 ^ 61) (hd : message.data = installData b) (hg : 1500 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (fun e => ∃ g, gas - 1500 ≤ g ∧ Known (codeWith imm) message 0xe3f
        [w b.size, w 68, w 0x13a, w 0x6d61fe70] 96 [(64, wordBytes 128#256)] g s ss .empty e) := by
  obtain ⟨sel, off, len, size⟩ := lifecycleWords (sel := 0x6d61fe70) (by decide) hb hd
  simp only [Nat.reducePow] at sel
  have := padded_lt b.size
  have := le_padded b.size
  cfg_dispatch 0xe3f [sel, off, len, size]
  exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

end WeightedValidator.Config
