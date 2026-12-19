import WeightedValidator.Config
import WeightedValidator.Proofs.Body
import BytecodeLogic.CodeHash
import BytecodeLogic.Logs
import BytecodeLogic.Top
import BytecodeLogic.Addresses

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

/-- Run a straight segment with the stronger gas rules and compose it with storage steps.
The open intermediate predicate is inferred from the last frame of the segment. -/
macro "cfg_to " n:num : tactic => `(tactic|
  (refine' Triple.seq (HoareGA.toG ?segment) ?next
   case segment =>
     repeat (fail_if_at_pc $n; validator_step; rotate_left)
     exact Triple.of_imp fun _ h => h))

/-- The high-gas run distinguishes the contract's own refusals from success. -/
def Result (valid : Prop) (effect : TransactionState → Prop) (e : Evm fork Nat) :=
  e.running = false ∧ ((¬valid ∧ e.error = some .revert) ∨
    (valid ∧ e.error = none ∧ e.output = .empty ∧ effect e.state))

variable {valid : Prop} {effect : TransactionState → Prop} {pc size : Nat}
  {tail : List U256} {facts : List (Nat × ByteArray)} {x y : U256}

/-- All of the edit error paths end in a REVERT of a buffer already written. -/
theorem reject (hf : .shapella ≤ fork) (hlt : pc < (codeWith imm).size)
    (hb : (codeWith imm)[pc] = 0xfd) (room : x.toNat + y.toNat ≤ size) (bad : ¬valid) :
    HoareG fork (Known (codeWith imm) message pc (x :: y :: tail) size facts gas s ss .empty)
      (Result valid effect) := by
  intro e h
  obtain ⟨z, hr, stop, -, err, -⟩ := (revertGA (size := y) (Nat.le_trans (by decide) hf)
    hlt hb (by rw [extendMemory_of_le (by rw [h.2.1]; exact room)]; exact Nat.zero_le _)).toG e h.1
  exact ⟨z, hr, stop, .inl ⟨bad, err⟩⟩

theorem finish (h : valid) (post : effect s) :
    HoareG fork (Known (codeWith imm) message 0x13b tail size facts gas s ss .empty)
      (Result valid effect) := by
  intro e hk
  obtain ⟨z, hr, stop, -, err, out, -, eq, -⟩ :=
    stopG (by validator_code) (by validator_code) e hk.1
  exact ⟨z, hr, stop, .inr ⟨h, err, out, eq.symm ▸ post⟩⟩

theorem loadThen {cost : Nat} {Q : Evm fork Nat → Prop}
    (hf : .shapella ≤ fork) (hlt : pc < (codeWith imm).size)
    (hb : (codeWith imm)[pc] = 0x54) (hg : 2100 + cost ≤ gas)
    (next : ∀ t u g, cost ≤ g → ReadsAs t s →
      HoareG fork (Known (codeWith imm) message (pc + 1)
        (read s message.currentTarget x :: tail) size facts g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message pc (x :: tail) size facts gas s ss .empty) Q := by
  refine Triple.seq (sload_knownGA (Nat.le_trans (by decide) hf) hlt hb rfl
    (Nat.le_trans (sloadPrice_le _) (by omega))).toG
    (next _ _ _ ?_ ((ReadsAs.refl _).recordStorageRead _ _))
  split <;> omega

theorem writeThen {cost : Nat} {Q : Evm fork Nat → Prop}
    (hf : .shapella ≤ fork) (hlt : pc < (codeWith imm).size)
    (hb : (codeWith imm)[pc] = 0x55) (can : CanStore message s) (hg : 110500 + cost ≤ gas)
    (next : ∀ t u g, cost ≤ g → SlotUpdate s t message.currentTarget x y →
      HoareG fork (Known (codeWith imm) message (pc + 1) tail size facts g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message pc (x :: y :: tail) size facts gas s ss .empty) Q := by
  have bound := storeGas_le fork
  obtain ⟨t, u, g, low, update, -, run⟩ := sstore_knownG (gas := gas) (key := x) (new := y)
    (rest := tail) (facts := facts) (rd := .empty) (size := size) (substate := ss)
    (Nat.le_trans (by decide) hf) hlt hb can.1 can.2 (by omega)
  exact Triple.seq run (next t u g (by omega) update)

theorem read_eq {t : TransactionState} (same : ReadsAs t s) (a : Address) (key : U256) :
    read t a key = read s a key := (same.1 a (by simp)).2.1 _

theorem canRead {t : TransactionState} (can : CanStore message s) (same : ReadsAs t s) :
    CanStore message t :=
  ⟨can.1, by rw [(same.1 _ (by simp)).1]; exact can.2⟩

theorem canWrite {t : TransactionState} (can : CanStore message s)
    (update : SlotUpdate s t message.currentTarget x y) : CanStore message t :=
  ⟨can.1, by rw [update.accounts]; exact can.2⟩

theorem beforeRead {r t : TransactionState} {a : Address} (same : ReadsAs s r)
    (update : SlotUpdate s t a x y) : SlotUpdate r t a x y :=
  ⟨update.written, fun b j ne => (update.other b j ne).trans ((same.1 b (by simp)).2.1 j),
    fun b => (update.accounts b).trans (same.1 b (by simp)).1,
    fun b j => (update.transient b j).trans ((same.1 b (by simp)).2.2 j),
    fun h => (update.codes h).trans (same.2 h)⟩

end WeightedValidator.Config
