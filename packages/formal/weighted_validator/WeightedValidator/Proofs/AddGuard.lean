import WeightedValidator.Proofs.OwnerRead

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {h o : U256} {id amount : Nat} {tail : List U256}
  {valid : Prop} {effect : TransactionState → Prop}

theorem different {x : Nat} {a : U256} (hx : x < 2 ^ 256) :
    sub (w x) a = 0 ↔ x = a.toNat := by
  rw [sub, BitVec.sub_eq_iff_eq_add, show (0 : U256) + a = a from BitVec.zero_add a]
  exact ⟨fun eq => by rw [← eq, w_toNat hx], fun eq => by rw [eq]; simp [w]⟩

-- The zero, self and zero-weight guards each have their own error block.
set_option maxHeartbeats 2300000 in
theorem checkNewId (hf : .shapella ≤ fork) (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24)
    (ht : tail.length ≤ 5) (hg : 390000 ≤ gas)
    (bad : valid → id ≠ message.caller.toU256.toNat ∧ id ≠ 0 ∧ amount ≠ 0)
    (next : ∀ g, 389000 ≤ g → id ≠ message.caller.toU256.toNat → id ≠ 0 → amount ≠ 0 →
      HoareG fork (Known (codeWith imm) message 0xa5d (256#256 :: w amount :: w id :: tail)
        384 (configMem h) g s ss .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message 0x981 (256#256 :: 0 :: w amount :: w id :: tail)
      384 (configMem h) gas s ss .empty) (Result valid effect) := by
  unfold configMem
  cfg_to 0x9a0
  rw [mask160r hi]
  by_cases self : sub (w id) message.caller.toU256 = 0
  · cfg_to 0x9d1
    exact reject hf (by validator_code) (by validator_code) (by decide)
      (fun v => (bad v).1 ((different (by omega)).mp self))
  cfg_to 0x9ed
  rw [mask160r hi]
  by_cases zero : w id = 0
  · cfg_to 0xa1e
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => (bad v).2.1
      (by have := congrArg BitVec.toNat zero; rw [w_toNat (by omega)] at this; exact this))
  cfg_to 0xa2b
  rw [mask24 hw]
  by_cases empty : amount = 0
  · rw [empty]
    cfg_to 0xa5c
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => (bad v).2.2 empty)
  have nz := nonzeroSub (by omega) empty
  cfg_to 0xa5d
  exact next _ (by omega) (fun eq => self ((different (by omega)).mpr eq))
    (fun eq => zero (by rw [eq]; rfl)) empty

-- The three record guards use both the normalized flag and the masked owner count.
set_option maxHeartbeats 2300000 in
theorem checkUnused (hf : .shapella ≤ fork) (ht : tail.length ≤ 5) (hg : 385000 ≤ gas)
    (bad : valid → weight o = 0 ∧ ¬removed o ∧ count h < 256)
    (next : ∀ g, 384000 ≤ g → weight o = 0 → ¬removed o → count h < 256 →
      HoareG fork (Known (codeWith imm) message 0xb91 (384#256 :: 256#256 :: tail)
        480 (ownerMem h o) g s ss .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message 0xae0
      (0xb12#256 :: isZero (w (weight o)) :: 384#256 :: 256#256 :: tail)
      480 (ownerMem h o) gas s ss .empty) (Result valid effect) := by
  unfold ownerMem
  have hw := weightBound o
  rw [isZero_w (by omega)]
  by_cases unused : weight o = 0
  case neg =>
    rw [ite_eq_right unused]
    cfg_to 0xb11
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => unused (bad v).1)
  rw [ite_eq_left unused]
  cfg_to 0xb1c
  by_cases marked : removed o
  · have eq : markWord o = 1 := by unfold removed at marked; unfold markWord; rw [decide_eq_true marked]; rfl
    rw [eq]
    cfg_to 0xb4d
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => (bad v).2.1 marked)
  have eq : isZero (markWord o) = 1 := by unfold removed at marked; unfold markWord; rw [decide_eq_false marked]; rfl
  rw [eq]
  cfg_to 0xb5f
  have bound := countBound h
  rw [mask16 bound, lessThan_w (by omega) (by decide)]
  by_cases room : count h < 256
  · rw [ite_eq_left room]
    cfg_to 0xb91
    exact next _ (by omega) unused marked room
  · rw [ite_eq_right room]
    cfg_to 0xb90
    exact reject hf (by validator_code) (by validator_code) (by decide) (fun v => room (bad v).2.2)

end WeightedValidator.Config
