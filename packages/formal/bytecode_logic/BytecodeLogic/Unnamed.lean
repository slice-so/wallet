import BytecodeLogic.Writes

/-!
# Reads and restores of unnamed memory

A load can name a word even when it grows memory. Saving the bytes outside a temporary
word lets the caller restore facts that overlap either edge of that word.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray} {pc size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)} {code : ByteArray}

/-- Load any word, extending memory as needed and recording the word as a fact. -/
theorem mload_unnamedGA {p : Nat} (hp : p < 2 ^ 256)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x51)
    (hg : 3 + growth size (p + 32) ≤ g) :
    HoareGA fork (Known code message pc (w p :: rest) size facts g state substate rd)
      (fun e => ∃ x, Known code message (pc + 1) (x :: rest) (memSize size (p + 32))
        ((p, wordBytes x) :: facts) (g - (3 + growth size (p + 32))) state substate rd e) := by
  rintro evm ⟨hat, hs, hm, hall⟩
  have he : extendMemory evm.memory.size [(w p, 32)] =
      ⟨growth size (p + 32), memSize size (p + 32) - size⟩ := by
    rw [hs]
    exact extendMemory_w (len := 32) hm (by decide) hp (by decide)
  obtain ⟨e, hr, ha⟩ := mloadGA (start := w p) hlt hbyte (by rw [he]; exact hg) evm hat
  rw [he, w_toNat hp] at ha
  dsimp only at ha
  let M := memoryExtend evm.memory (memSize size (p + 32) - size)
  have heq : e.memory = M := ha.2.2.2.2.2.1
  have hM : M.size = memSize size (p + 32) := by
    unfold M
    rw [size_memoryExtend, hs, Nat.add_sub_cancel' (le_memSize _ _)]
  have fit : p + 32 ≤ M.size := hM.symm ▸ le_memSize' _ _
  refine ⟨e, hr, loadWord (memoryReadBytes M p 32) 0 32, by rw [heq]; exact ha,
    heq ▸ hM, memSize_mod hm, ?_⟩
  rw [heq]
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · have hb := size_memoryReadBytes fit
    dsimp only
    rw [wordBytes_loadWord (b := memoryReadBytes M p 32) (by omega), memoryReadBytes_of_size hb]
    simpa only [Nat.zero_add] using (holds_self M).read fit
  · exact holdsAll_memoryExtend hall _ q hq

/-- A word already inside memory costs three gas even if the frame has no fact for it. -/
theorem mload_insideGA {p : Nat} (hp : p < 2 ^ 256)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x51) (hin : p + 32 ≤ size) (hg : 3 ≤ g) :
    HoareGA fork (Known code message pc (w p :: rest) size facts g state substate rd)
      (fun e => ∃ x, Known code message (pc + 1) (x :: rest) size
        ((p, wordBytes x) :: facts) (g - 3) state substate rd e) := by
  have hz : growth size (p + 32) = 0 := by simp [growth, memSize_of_le hin]
  simpa only [memSize_of_le hin, hz, Nat.add_zero] using
    (mload_unnamedGA (message := message) (rest := rest) (facts := facts) (state := state)
      (substate := substate) (rd := rd) (size := size) (g := g) hp hlt hbyte (by omega))

private theorem suffix_mod (b : ByteArray) {n : Nat} (hn : n ≤ 32) :
    beAt b 0 32 % 256 ^ n = beAt b (32 - n) n := by
  have hd := beAt_add b 0 (32 - n) n
  rw [Nat.sub_add_cancel hn, Nat.zero_add] at hd
  rw [hd, Nat.add_mod, Nat.mul_mod_left, Nat.zero_add, Nat.mod_mod]
  exact Nat.mod_eq_of_lt (beAt_lt _ _ _)

private theorem same_read {M a b : ByteArray} {p q i j n : Nat}
    (ha : Holds M p a) (hb : Holds M q b) (hoff : p + j = q + i)
    (hj : j + n ≤ a.size) (hi : i + n ≤ b.size) : beAt a j n = beAt b i n := by
  apply beAt_congr
  intro t ht
  rw [← ha.byteAtOrZero_eq (i := j + t) (by omega),
    ← hb.byteAtOrZero_eq (i := i + t) (by omega), ← Nat.add_assoc, hoff, Nat.add_assoc]

/-- The suffix of a word in memory determines the low digits of the loaded number. -/
theorem low_read {M b : ByteArray} {x : U256} {p q i n : Nat}
    (hx : Holds M p (wordBytes x)) (hb : Holds M q b)
    (hn : n ≤ 32) (hoff : p + (32 - n) = q + i) (hi : i + n ≤ b.size) :
    x.toNat % 256 ^ n = beAt b i n := by
  have ha : beAt (wordBytes x) 0 32 = x.toNat := by
    rw [wordBytes_toNat, beAt_word]
    exact Nat.mod_eq_of_lt x.isLt
  exact (congrArg (· % 256 ^ n) ha.symm).trans ((suffix_mod _ hn).trans
    (same_read hx hb hoff (by rw [size_wordBytes, Nat.sub_add_cancel hn]; omega) hi))

/-- Each of the four six-bit fields uses only the low three bytes. -/
theorem six_bits {x : U256} {v k : Nat} (hx : x.toNat % 256 ^ 3 = v)
    (hk : k = 18 ∨ k = 12 ∨ k = 6 ∨ k = 0) :
    bitwiseAnd (bitwiseShr (w k) x) 63#256 = w (v / 2 ^ k % 64) := by
  have he : x = w x.toNat := by simp [w]
  conv => lhs; rw [he, shr_w k (by omega) x.isLt]
  rw [and_w (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) x.isLt) (by decide),
    show (63 : Nat) = 2 ^ 6 - 1 by decide, Nat.and_two_pow_sub_one_eq_mod]
  congr 1
  rcases hk with rfl | rfl | rfl | rfl <;> omega

/-- A write disjoint from every fact leaves the list intact. -/
theorem keep_apart {s n : Nat}
    (h : ∀ q ∈ facts, q.1 + q.2.size ≤ s ∨ s + n ≤ q.1) : keep s n facts = facts := by
  induction facts with
  | nil => rfl
  | cons q qs ih =>
    have ha : Apart s n q := by simpa [Apart] using h q (by simp)
    change outside s n q ++ keep s n qs = _
    rw [ih (fun x hx => h x (List.mem_cons_of_mem _ hx))]
    simp [outside, ha]

/-- The extra charge for two increasing memory bounds telescopes. -/
theorem growth_pair {s a b : Nat} (hm : s % 32 = 0) (hab : a ≤ b) :
    growth s a + growth (memSize s a) b = growth s b := by
  have := memoryGasCost_mono (le_memSize s a)
  have := memoryGasCost_mono (memSize_mono (S := s) hab)
  unfold growth
  rw [memSize_grow hm hab]
  omega

/-- A shorter fact at the same address supplies the prefix of a longer one. -/
theorem prefix_read {M a b : ByteArray} {p : Nat}
    (ha : Holds M p a) (hb : Holds M p b) (hle : a.size ≤ b.size) : Holds b 0 a := by
  apply Holds.of_byteAtOrZero (by omega)
  intro i hi
  rw [Nat.zero_add, ← hb.byteAtOrZero_eq (by omega), ha.byteAtOrZero_eq hi]

/-- A prefix of a known range is also present in memory. -/
theorem prefix_hold {M a b : ByteArray} {p : Nat} (hb : Holds M p b) (ha : Holds b 0 a) :
    Holds M p a := by
  have := ha.1
  have := hb.1
  apply Holds.of_byteAtOrZero (by omega)
  intro i hi
  rw [hb.byteAtOrZero_eq (by omega)]
  simpa only [Nat.zero_add] using ha.byteAtOrZero_eq hi

/-- Save each byte between two bounds except the temporary word. The representation
allows facts to straddle either end of the word and the upper bound to exceed memory. -/
def savedBytes (M : ByteArray) (lo hi a : Nat) : List (Nat × ByteArray) :=
  (((List.range (min hi M.size)).filter fun i =>
    decide (lo ≤ i ∧ (i < a ∨ a + 32 ≤ i))).map fun i => (i, memoryReadBytes M i 1))

theorem saved_bounds {M : ByteArray} {lo hi a : Nat} {q : Nat × ByteArray}
    (hq : q ∈ savedBytes M lo hi a) :
    lo ≤ q.1 ∧ q.1 + q.2.size ≤ hi ∧ (q.1 + q.2.size ≤ a ∨ a + 32 ≤ q.1) := by
  obtain ⟨i, hi', rfl⟩ := List.mem_map.mp hq
  simp only [List.mem_filter, List.mem_range, decide_eq_true_eq] at hi'
  simp only [size_memoryReadBytes (memory := M) (start := i) (size := 1) (by omega)]
  omega

theorem saved_holds (M : ByteArray) (lo hi a : Nat) : HoldsAll M (savedBytes M lo hi a) := by
  intro q hq
  obtain ⟨i, hi', rfl⟩ := List.mem_map.mp hq
  have h := List.mem_range.mp (List.mem_filter.mp hi').1
  simpa only [Nat.zero_add] using (holds_self M).read (offset := i) (length := 1) (by omega)

/-- Restoring the cached word recovers all named ranges between the bounds. -/
theorem restore_saved {M N : ByteArray} {lo hi a : Nat} {x : U256}
    (hx : Holds M a (wordBytes x)) (hx' : Holds N a (wordBytes x))
    (hs : HoldsAll N (savedBytes M lo hi a)) (hn : hi ≤ N.size)
    {p : Nat} {b : ByteArray} (hb : Holds M p b) (hp : lo ≤ p) (he : p + b.size ≤ hi) :
    Holds N p b := by
  apply Holds.of_byteAtOrZero (by omega)
  intro i hi'
  rw [← hb.byteAtOrZero_eq hi']
  by_cases h : p + i < a ∨ a + 32 ≤ p + i
  · have fit := hb.1
    have hh : (p + i, memoryReadBytes M (p + i) 1) ∈ savedBytes M lo hi a := by
      apply List.mem_map.mpr
      refine ⟨p + i, ?_, rfl⟩
      simp only [List.mem_filter, List.mem_range, decide_eq_true_eq]
      omega
    have h₁ : Holds N (p + i) (memoryReadBytes M (p + i) 1) := hs _ hh
    have h₂ : Holds M (p + i) (memoryReadBytes M (p + i) 1) := saved_holds M lo hi a _ hh
    have ht : 0 < (memoryReadBytes M (p + i) 1).size := by
      rw [size_memoryReadBytes (by omega)]
      decide
    exact (h₁.byteAtOrZero_eq ht).trans (h₂.byteAtOrZero_eq ht).symm
  · have ht : p + i - a < (wordBytes x).size := by rw [size_wordBytes]; omega
    rw [show p + i = a + (p + i - a) by omega, hx'.byteAtOrZero_eq ht, hx.byteAtOrZero_eq ht]

/-- Read three bytes as a big-endian number. -/
theorem beAt_three_bytes (a b c : UInt8) :
    beAt ⟨#[a, b, c]⟩ 0 3 = a.toNat * 2 ^ 16 + b.toNat * 2 ^ 8 + c.toNat := by
  rw [beAt_add _ 0 1 2, beAt_add _ (0 + 1) 1 1, beAt_one, beAt_one, beAt_one]
  change a.toNat * 65536 + (b.toNat * 256 + c.toNat) = _
  rw [Nat.add_assoc]

end BytecodeLogic
