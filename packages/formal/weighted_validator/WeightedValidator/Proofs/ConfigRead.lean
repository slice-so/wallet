import WeightedValidator.Proofs.ConfigSteps

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

theorem totalBits (h : U256) : bitwiseAnd h 0xffffff#256 = w (total h) :=
  slotMaskRight _ (n := 24) (by decide)

theorem lowBits (h : U256) : bitwiseAnd 0xffffff#256 h = w (total h) :=
  slotMask _ (n := 24) (by decide)

private theorem divNat (x : U256) {d : Nat} (hd : 0 < d) (bd : d < 2 ^ 256) :
    (div x (w d)).toNat = x.toNat / d := by
  have ne : w d ≠ 0 := by
    intro he
    have := congrArg BitVec.toNat he
    rw [w_toNat bd] at this
    exact (Nat.ne_of_gt hd) this
  rw [div, ite_eq_right ne, BitVec.toNat_ofNat, w_toNat bd,
    Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) x.isLt)]

theorem quorumBits (h : U256) :
    bitwiseAnd 0xffffff#256 (div h 16777216#256) = w (threshold h) := by
  rw [slotMask _ (n := 24) (by decide), divNat _ (d := 16777216) (by decide) (by decide)]
  rfl

theorem headBits (h : U256) :
    bitwiseAnd (div h 281474976710656#256) 0xffffffffffffffffffffffffffffffffffffffff#256 =
      w (firstOwner h) := by
  rw [slotMaskRight _ (n := 160) (by decide), divNat _ (d := 281474976710656) (by decide) (by decide)]
  rfl

theorem countBits (h : U256) :
    bitwiseAnd 65535#256 (div h 411376139330301510538742295639337626245683966408394965837152256#256) = w (count h) := by
  rw [slotMask _ (n := 16) (by decide), divNat _ (d := 411376139330301510538742295639337626245683966408394965837152256) (by decide) (by decide)]
  rfl

theorem mask24 {x : Nat} (hx : x < 2 ^ 24) : bitwiseAnd 0xffffff#256 (w x) = w x := by
  rw [slotMask _ (n := 24) (by decide), w_toNat (by omega), Nat.mod_eq_of_lt hx]

theorem mask24r {x : Nat} (hx : x < 2 ^ 24) : bitwiseAnd (w x) 0xffffff#256 = w x :=
  (BitVec.and_comm ..).trans (mask24 hx)

theorem mask160 {x : Nat} (hx : x < 2 ^ 160) :
    bitwiseAnd 0xffffffffffffffffffffffffffffffffffffffff#256 (w x) = w x := by
  rw [slotMask _ (n := 160) (by decide), w_toNat (by omega), Nat.mod_eq_of_lt hx]

theorem mask160r {x : Nat} (hx : x < 2 ^ 160) :
    bitwiseAnd (w x) 0xffffffffffffffffffffffffffffffffffffffff#256 = w x :=
  (BitVec.and_comm ..).trans (mask160 hx)

theorem nonzeroSub {x : Nat} (hx : x < 2 ^ 256) (ne : x ≠ 0) : sub 0 (w x) ≠ 0 := by
  simp [sub]
  intro eq
  have := congrArg BitVec.toNat eq
  rw [w_toNat hx] at this
  exact ne this

def configMem (h : U256) :=
  [(352, wordBytes (w (count h))), (320, wordBytes (w (firstOwner h))),
   (288, wordBytes (w (threshold h))), (256, wordBytes (w (total h))), (64, wordBytes 384#256)]

-- The shared _installed routine allocates and decodes four words and has two exits.
set_option maxHeartbeats 3200000 in
theorem readInstalled {tail : List U256} {ret : U256} {cost : Nat}
    {valid : Prop} {effect : TransactionState → Prop}
    (ht : tail.length ≤ 10) (hf : .shapella ≤ fork) (hg : 4000 + cost ≤ gas)
    (dest : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true)
    (bad : total (read s message.currentTarget (slot message.caller 0)) = 0 → ¬valid)
    (next : ∀ t u g, cost ≤ g → ReadsAs t s →
      let h := read s message.currentTarget (slot message.caller 0)
      total h ≠ 0 → HoareG fork (Known (codeWith imm) message ret.toNat
        (w 256 :: 0 :: tail) 384 (configMem h) g t u .empty) (Result valid effect)) :
    HoareG fork (Known (codeWith imm) message 0x2292 (ret :: 0 :: tail)
      96 [(64, wordBytes 128#256)] gas s ss .empty) (Result valid effect) := by
  cfg_to 0x22cf
  refine loadThen (cost := 1000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro t u g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x233f
  rw [countBits, headBits, quorumBits, totalBits, ← slot]
  let h := read s message.currentTarget (slot message.caller 0)
  by_cases zero : total h = 0
  · have eq : sub 0 (w (total h)) = 0 := by rw [zero]; rfl
    cfg_to 0x0e90
    exact reject hf (by validator_code) (by validator_code) (by decide) (bad zero)
  · have nz := nonzeroSub (x := total h) (by unfold total; omega) zero
    cfg_to 0x2375
    refine Triple.seq (Known.of_atGA fun _ => jumpGA (pc := 0x2375)
      (by validator_code) (by validator_code) (by omega) dest).toG ?_
    refine Triple.consequence (next t u _ ?_ same zero)
      (fun _ hk => hk.mono (by intro f hf; simp only [configMem, List.mem_cons,
        List.mem_nil_iff, or_false] at hf ⊢; grind)) (fun _ hq => hq)
    omega

end WeightedValidator.Config
