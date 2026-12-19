import WeightedValidator.Proofs.OwnerEnd
import WeightedValidator.Proofs.OwnerStore
import WeightedValidator.Proofs.AddGuard

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {h : U256} {id amount : Nat} {valid : Prop} {effect : TransactionState → Prop}
  {tail : List U256}

theorem mask16r {x : Nat} (hx : x < 2 ^ 16) : bitwiseAnd (w x) 65535#256 = w x :=
  (BitVec.and_comm ..).trans (mask16 hx)

-- Follow both checked arithmetic helpers and the panic block on uint24 overflow.
set_option maxHeartbeats 2600000 in
theorem grow (hf : .shapella ≤ fork) (hw : amount < 2 ^ 24) (room : count h < 256)
    (ht : tail.length ≤ 5) (hg : 269000 ≤ gas)
    (bad : valid → total h + amount < 2 ^ 24)
    (next : ∀ g, 267000 ≤ g → total h + amount < 2 ^ 24 →
      HoareG fork (Known (codeWith imm) message 0xc96
        (w (count h + 1) :: 352#256 :: w (count h) :: 384#256 :: 256#256 :: w amount :: w id :: tail)
        576 [(256, wordBytes (w (total h + amount))), (320, wordBytes (w id)),
          (64, wordBytes 576#256), (288, wordBytes (w (threshold h))), (352, wordBytes (w (count h)))]
        g s ss .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message 0xc6c
      (w id :: 320#256 :: 384#256 :: 256#256 :: w amount :: w id :: tail)
      576 (growingMem h) gas s ss .empty) (Result valid effect) := by
  unfold growingMem
  cfg_to 0x37da
  have bound := totalBound h
  rw [mask24 hw, mask24 bound, add_w, Nat.add_comm amount, greaterThan_w (by omega) (by decide)]
  by_cases fit : total h + amount < 2 ^ 24
  case neg =>
    rw [ite_eq_left (show total h + amount > 16777215 by omega)]
    cfg_to 0x3770
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => fit (bad v))
  rw [ite_eq_right (show ¬total h + amount > 16777215 by omega)]
  cfg_to 0x37f1
  rw [mask24 fit, mask16r (countBound h)]
  have nz : sub (w (count h)) 65535#256 ≠ 0 := by
    rw [Ne, different (by omega)]
    change count h ≠ 65535
    omega
  cfg_to 0xc96
  rw [add_w, Nat.add_comm 1]
  exact next _ (by omega) fit

-- The updated count is stored in memory before all four packed fields are merged.
set_option maxHeartbeats 2800000 in
theorem storeGrown {Q : Evm fork Nat → Prop} (hf : .shapella ≤ fork) (can : CanStore message s)
    (hi : id < 2 ^ 160) (fit : total h + amount < 2 ^ 24) (room : count h < 256)
    (hg : 267000 ≤ gas) (ht : tail.length ≤ 5)
    (next : ∀ t u g, 150000 ≤ g →
      SlotUpdate s t message.currentTarget (slot message.caller 0)
        (header (read s message.currentTarget (slot message.caller 0))
          (total h + amount) (threshold h) id (count h + 1)) →
      HoareG fork (Known (codeWith imm) message 0xd91
        (message.caller.toU256 :: 0 :: w (count h) :: 384#256 :: 256#256 :: w amount :: w id :: tail)
        576 (editMem 576 (w (total h + amount)) (w (threshold h))) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xc96
      (w (count h + 1) :: 352#256 :: w (count h) :: 384#256 :: 256#256 :: w amount :: w id :: tail)
      576 [(256, wordBytes (w (total h + amount))), (320, wordBytes (w id)),
        (64, wordBytes 576#256), (288, wordBytes (w (threshold h))), (352, wordBytes (w (count h)))]
      gas s ss .empty) Q := by
  cfg_to 0xcb2
  refine loadThen (cost := 264000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0xd90
  have hc : count h + 1 < 2 ^ 16 := by omega
  rw [mask24r fit, mask24 (thresholdBound h), mask160 hi, mask16 hc, mask16 hc]
  have pack := packHeader (len := count h + 1) (read s message.currentTarget (slot message.caller 0))
    fit (thresholdBound h) hi
  simp only [Nat.reducePow, slot] at pack
  rw [pack]
  refine writeThen (cost := 150000) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine keepMem (next t u g' low' (beforeRead same update)) ?_
  intro f mem
  simp only [editMem, List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢
  grind

end WeightedValidator.Config
