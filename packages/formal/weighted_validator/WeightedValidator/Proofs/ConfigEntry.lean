import WeightedValidator.Config
import WeightedValidator.Proofs.Body

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

macro "cfg_dispatch " n:num " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | validator_step | (cnorm [$ls,*]; validator_step)))

private theorem argMask {x n : Nat} (hx : x < 2 ^ n) : x &&& (2 ^ n - 1) = x := by
  rw [Nat.and_two_pow_sub_one_eq_mod, Nat.mod_eq_of_lt hx]

private theorem oneWord {sel x : Nat} (hs : sel < 2 ^ 32) (hx : x < 2 ^ 256)
    (hd : message.data = beBytes 4 sel ++ word x) :
    beAt message.data 0 32 / 2 ^ 224 = sel ∧ beAt message.data 4 32 = x ∧ message.data.size = 36 := by
  have high := beAt_div message.data 0 4 28
  rw [hd] at high ⊢
  simp only [Nat.reduceAdd, Nat.reducePow] at high ⊢
  refine ⟨?_, ?_, by sz⟩
  · rw [high, beAt_append_left (by sz), beAt_beBytes, Nat.mod_eq_of_lt hs]
  · rw [beAt_append_right (by sz), size_beBytes, Nat.sub_self, beAt_word, Nat.mod_eq_of_lt hx]

private theorem twoWords {sel x y : Nat} (hs : sel < 2 ^ 32) (hx : x < 2 ^ 160)
    (hy : y < 2 ^ 24) (hd : message.data = beBytes 4 sel ++ word x ++ word y) :
    beAt message.data 0 32 / 2 ^ 224 = sel ∧ beAt message.data 4 32 = x ∧
    beAt message.data 36 32 = y ∧ message.data.size = 68 := by
  have high := beAt_div message.data 0 4 28
  rw [hd] at high ⊢
  simp only [Nat.reduceAdd, Nat.reducePow] at high ⊢
  refine ⟨?_, ?_, ?_, by sz⟩
  · rw [high, beAt_append_left (by sz), beAt_append_left (by sz), beAt_beBytes, Nat.mod_eq_of_lt hs]
  · rw [beAt_append_left (by sz), beAt_append_right (by sz), size_beBytes, Nat.sub_self,
      beAt_word, Nat.mod_eq_of_lt (by omega)]
  · rw [beAt_append_right (by sz), ByteArray.size_append, size_beBytes, size_word,
      show 36 - (4 + 32) = 0 by rfl, beAt_word, Nat.mod_eq_of_lt (by omega)]

-- Dispatch and the ABI helpers take over eighty instruction steps.
set_option maxHeartbeats 2600000 in
theorem thresholdEntry (hf : .shapella ≤ fork) (hv : message.value = 0)
    {amount : Nat} (hw : amount < 2 ^ 24)
    (hd : message.data = thresholdData amount) (hg : 1000 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (fun e => ∃ g, gas - 1000 ≤ g ∧ Known (codeWith imm) message 0x1c4a
        [w amount, w 0x13a, w 0xd00c1862] 96 [(64, wordBytes 128#256)] g s ss .empty e) := by
  obtain ⟨sel, x, size⟩ := oneWord (sel := 0xd00c1862) (by decide) (x := amount) (by omega) hd
  simp only [Nat.reducePow] at sel
  have amountMask : amount &&& 16777215 = amount := argMask (n := 24) hw
  cfg_dispatch 0x1c4a [hv, sel, x, size, amountMask]
  exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

-- Dispatch and the ABI helpers take over eighty instruction steps.
set_option maxHeartbeats 2600000 in
theorem removeEntry (hf : .shapella ≤ fork) (hv : message.value = 0)
    {id : Nat} (hi : id < 2 ^ 160)
    (hd : message.data = removeData id) (hg : 1000 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (fun e => ∃ g, gas - 1000 ≤ g ∧ Known (codeWith imm) message 0x0466
        [w id, w 0x13a, w 0x173825d9] 96 [(64, wordBytes 128#256)] g s ss .empty e) := by
  obtain ⟨sel, x, size⟩ := oneWord (sel := 0x173825d9) (by decide) (x := id) (by omega) hd
  simp only [Nat.reducePow] at sel
  have idMask : id &&& 1461501637330902918203684832716283019655932542975 = id := argMask (n := 160) hi
  cfg_dispatch 0x0466 [hv, sel, x, size, idMask]
  exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

-- Dispatch and the ABI helpers take over eighty instruction steps.
set_option maxHeartbeats 2600000 in
theorem addEntry (hf : .shapella ≤ fork) (hv : message.value = 0)
    {id amount : Nat} (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24)
    (hd : message.data = addData id amount) (hg : 1000 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (fun e => ∃ g, gas - 1000 ≤ g ∧ Known (codeWith imm) message 0x0978
        [w amount, w id, w 0x13a, w 0x6310492f] 96 [(64, wordBytes 128#256)] g s ss .empty e) := by
  obtain ⟨sel, x, y, size⟩ := twoWords (sel := 0x6310492f) (by decide) hi hw hd
  simp only [Nat.reducePow] at sel
  have idMask : id &&& 1461501637330902918203684832716283019655932542975 = id := argMask (n := 160) hi
  have amountMask : amount &&& 16777215 = amount := argMask (n := 24) hw
  cfg_dispatch 0x0978 [hv, sel, x, y, size, idMask, amountMask]
  exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

-- Dispatch and the ABI helpers take over eighty instruction steps.
set_option maxHeartbeats 2600000 in
theorem weightEntry (hf : .shapella ≤ fork) (hv : message.value = 0)
    {id amount : Nat} (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24)
    (hd : message.data = weightData id amount) (hg : 1000 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (fun e => ∃ g, gas - 1000 ≤ g ∧ Known (codeWith imm) message 0x1e3e
        [w amount, w id, w 0x13a, w 0xe35dd73d] 96 [(64, wordBytes 128#256)] g s ss .empty e) := by
  obtain ⟨sel, x, y, size⟩ := twoWords (sel := 0xe35dd73d) (by decide) hi hw hd
  simp only [Nat.reducePow] at sel
  have idMask : id &&& 1461501637330902918203684832716283019655932542975 = id := argMask (n := 160) hi
  have amountMask : amount &&& 16777215 = amount := argMask (n := 24) hw
  cfg_dispatch 0x1e3e [hv, sel, x, y, size, idMask, amountMask]
  exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

end WeightedValidator.Config
