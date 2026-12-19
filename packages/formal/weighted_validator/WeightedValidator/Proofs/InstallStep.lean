import WeightedValidator.Proofs.InstallHeader
import WeightedValidator.Proofs.InstallGuard
import WeightedValidator.Proofs.InstallRead
import WeightedValidator.Proofs.InstallWrite
import WeightedValidator.Proofs.InstallEvent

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

theorem headTotal (h : U256) (id : Nat) : total (putHead h id) = total h := by
  have eq : w (total (putHead h id)) = w (total h) := by
    rw [← totalBits,← totalBits,putHead,bitwiseAnd,bitwiseAnd,
      BitVec.and_or_distrib_right,BitVec.and_assoc]
    simp only [BitVec.reduceAnd]
    have zero : bitwiseAnd (w (id * 2 ^ 48)) 0xffffff#256 = 0 := by
      rw [slotMaskRight _ (n := 24) (by decide),BitVec.toNat_ofNat]
      rw [Nat.mod_mod_of_dvd _ (show 2 ^ 24 ∣ 2 ^ 256 by decide)]
      rw [Nat.mod_eq_zero_of_dvd (Nat.dvd_trans (by decide : 2 ^ 24 ∣ 2 ^ 48) (Nat.dvd_mul_left _ _))]
      rfl
    change w (id * 2 ^ 48) &&& 0xffffff#256 = 0#256 at zero
    rw [zero,BitVec.or_zero]
  have e := congrArg BitVec.toNat eq
  rwa [w_toNat (Nat.lt_trans (totalBound _) (by decide)),
    w_toNat (Nat.lt_trans (totalBound _) (by decide))] at e

theorem increment (h : U256) (fit : total h + amount < 2 ^ 24) :
    total (putTotal h amount) = total h + amount := by
  have eq : w (total (putTotal h amount)) = w (total h + amount) := by
    rw [← totalBits,putTotal,bitwiseAnd,BitVec.and_or_distrib_right,BitVec.and_assoc]
    simp only [BitVec.reduceAnd,
      BitVec.and_zero,BitVec.zero_or]
    exact mask24r fit
  have e := congrArg BitVec.toNat eq
  rwa [w_toNat (Nat.lt_trans (totalBound _) (by decide)),
    w_toNat (Nat.lt_trans fit (by decide))] at e

theorem Arrays.more {p' : Nat} (data : Arrays n p facts) (le : p ≤ p') : Arrays n p' facts :=
  ⟨data.1,data.2.1,fun f mem => ⟨(data.2.2 f mem).1,Nat.le_trans (data.2.2 f mem).2 le⟩⟩

private theorem combine {r t z : TransactionState} {a : Address} {k x y : U256}
    (first : SlotUpdate r t a k x) (second : SlotUpdate t z a k y) :
    SlotUpdate r z a k y :=
  ⟨second.written,fun b j hj => (second.other b j hj).trans (first.other b j hj),
    fun b => (second.accounts b).trans (first.accounts b),
    fun b j => (second.transient b j).trans (first.transient b j),
    fun hash => (second.codes hash).trans (first.codes hash)⟩

-- Relate the first record read and both updates to the original header.
set_option maxHeartbeats 1300000 in
theorem loopStep (hf : .shapella ≤ fork) (can : CanStore message s) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hid : id < 2 ^ 160) (hw : amount < 2 ^ 24)
    (bad : ¬ ((id ≠ message.caller.toU256.toNat ∧ id ≠ 0 ∧ amount ≠ 0) ∧
        (weight (record s message.currentTarget message.caller id) = 0 ∧
        ¬removed (record s message.currentTarget message.caller id)) ∧
        total (read s message.currentTarget (slot message.caller 0)) + amount < 2 ^ 24) → Closes Q)
    (distinct : (slot message.caller 0).toBeBytes ≠ (ownerSlot message.caller (w id)).toBeBytes)
    (hp : 128 ≤ p) (top : p + 224 ≤ 131072) (hs : 96 ≤ size) (bound : size ≤ 131072)
    (hg : 880000 + cost ≤ gas)
    (post : ∀ t u g size', cost ≤ g → CanStore message t → p + 192 ≤ size' → size' ≤ 131072 →
      id ≠ message.caller.toU256.toNat → id ≠ 0 → amount ≠ 0 →
      weight (record s message.currentTarget message.caller id) = 0 →
      ¬removed (record s message.currentTarget message.caller id) →
      total (read s message.currentTarget (slot message.caller 0)) + amount < 2 ^ 24 →
      steps s t message.currentTarget message.caller id amount →
      HoareG fork (Known (codeWith imm) message 0x10a2
        (frame (i + 1) n flag key salt q tail)
        size' ((64,wordBytes (w (p + 192))) :: facts) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x10a2 (frame i n flag key salt q tail)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  refine loopInputs (cost := 825000 + cost) hf ht hi hn data elem hid hw hp (by omega)
    bound (by omega) (fun h => bad (fun ok => h ok.1)) ?_
  intro g low other nz pos
  refine existingKey (cost := 823000 + cost) hf ht hi hn data elem hid hs (by omega) ?_
  intro g₁ l₁
  refine existingRead (cost := 587000 + cost) hf ht data hp (by omega) bound (by omega)
    (fun h => bad (fun ok => h ok.2.1)) ?_
  intro r v g₂ m₂ same l₂ room₂ b₂ unused fresh
  have d₂ : Arrays n (p + 96) facts := data.more (by omega)
  refine newRecord (cost := 427000 + cost) hf ht hi hn d₂ elem hw (by omega)
    (by omega) (by omega) b₂ (by omega) ?_
  intro r' v' g₃ m₃ same' l₃ room₃ b₃
  rw [read_eq same]
  have before := same'.trans same
  refine loopWrite (cost := 307000 + cost) hf (canRead can before) ht hi hn d₂ elem hid hw
    (firstBound _) (by omega) room₃ b₃ (by omega) ?_
  intro t u g₄ l₄ written
  have can₄ := canWrite (canRead can before) written
  unfold record at written
  rw [read_eq before] at written
  have ow := beforeRead before written
  have d₃ : Arrays n (p + 96 + 96) facts := data.more (by omega)
  refine loopHead (cost := 187000 + cost) hf can₄ ht hi hn d₃ elem hid (by omega) (by omega) ?_
  intro a c g₅ l₅ linked
  have can₅ := canWrite can₄ linked
  have unchanged : read t message.currentTarget (slot message.caller 0) =
      read s message.currentTarget (slot message.caller 0) := ow.other _ _ (.inr distinct)
  rw [unchanged] at linked
  have head : read a message.currentTarget (slot message.caller 0) =
      putHead (read s message.currentTarget (slot message.caller 0)) id := linked.written
  refine loopTotal (cost := 67000 + cost) hf can₅ ht hi hn d₃ elem hw (by omega) (by omega)
    (by rw [head,headTotal]; exact fun h => bad (fun ok => h ok.2.2)) ?_
  intro z y g₆ l₆ fit added
  rw [head,headTotal] at fit
  have can₆ := canWrite can₅ added
  rw [head] at added
  refine loopEvent (cost := cost) can₆ ht hi hn d₃ elem (by omega) (by omega) b₃ (by omega) ?_
  intro y' g₇ m₇ l₇ ge b₇
  exact post z y' g₇ m₇ l₇ can₆ (by omega) b₇ other nz pos unused fresh fit ⟨t,ow,combine linked added⟩

end WeightedValidator.Config.Install
