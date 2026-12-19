import WeightedValidator.Proofs.InstallDeny

namespace WeightedValidator.Config.Install

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}
  {i n id amount p size cost : Nat} {tail : List U256}
  {flag key q salt : U256} {facts : List (Nat × ByteArray)} {Q : Evm fork Nat → Prop}

-- The owner is materialized into three words before the two membership checks.
set_option maxHeartbeats 3600000 in
theorem existingRead (hf : .shapella ≤ fork) (ht : tail.length ≤ 5)
    (data : Arrays n p facts) (hp : 128 ≤ p) (top : p + 128 ≤ 131072) (hs : size ≤ 131072)
    (hg : 215000 + cost ≤ gas)
    (bad : ¬ (weight (record s message.currentTarget message.caller id) = 0 ∧
        ¬removed (record s message.currentTarget message.caller id)) → Closes Q)
    (post : ∀ t u g size', ReadsAs t s → cost ≤ g → p + 96 ≤ size' → size' ≤ 131072 →
      weight (record s message.currentTarget message.caller id) = 0 →
      ¬removed (record s message.currentTarget message.caller id) →
      HoareG fork (Known (codeWith imm) message 0x1313
        (w p :: frame i n flag key salt q tail)
        size' ((64,wordBytes (w (p + 96))) :: facts) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x125c
      (ownerSlot message.caller (w id) :: w p :: 32#256 :: 64#256 ::
        0xffffffffffffffffffffffffffffffffffffffff#256 :: 0 :: frame i n flag key salt q tail)
      size ((64,wordBytes (w (p + 96))) :: facts) gas s ss .empty) Q := by
  let o := record s message.currentTarget message.caller id
  unfold frame
  refine loadThen (cost := 211000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro t u g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x1265
  rw [weightBits]
  refine store (cost := 159000 + cost) (by validator_code) (by validator_code)
    hs (by omega) (by omega) ?_
  intro S G _ _ bound budget
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x1276
  rw [add_w p 32]
  refine store (cost := 107000 + cost) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S' G' _ _ bound' budget'
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x129e
  rw [add_w p 64,markBits]
  refine store (cost := 56000 + cost) (by validator_code) (by validator_code)
    bound' (by omega) (by omega) ?_
  intro S'' G'' _ endMem bound'' budget''
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x12a5
  rw [show read s message.currentTarget (ownerSlot message.caller (w id)) = o from rfl]
  by_cases unused : weight o = 0
  case neg =>
    have fit := weightBound o
    rw [isZero_w (by omega : weight o < 2 ^ 256),ite_eq_right unused]
    throw_at 0x12d6 on (bad (fun h => unused h.1)) with hf, bound''
  rw [unused]
  cfg_to 0x12dc
  rw [add_w 64 p,Nat.add_comm 64 p]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_self ..) (by omega)) ?_
  simp only [Nat.reduceAdd]
  by_cases fresh : ¬removed o
  case neg =>
    have mark : markWord o = 1 := by
      unfold markWord
      rw [decide_eq_true (show o.toNat / 2 ^ 184 % 256 ≠ 0 from Classical.byContradiction fresh)]
      rfl
    rw [mark]
    throw_at 0x1312 on (bad (fun h => fresh h.2)) with hf, bound''
  have mark : markWord o = 0 := by
    unfold markWord
    rw [decide_eq_false (show ¬(o.toNat / 2 ^ 184 % 256 ≠ 0) from fresh)]
    rfl
  rw [mark]
  cfg_to 0x1313
  refine keepMem (post t u _ _ same (by omega) (by omega) bound'' unused fresh) ?_
  exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem))

end WeightedValidator.Config.Install
