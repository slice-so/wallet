import BytecodeLogic.Words

/-!
# Memory at offsets that are not numerals

EthLib's rules for frames that know ranges of memory (`Known`) price the growth of memory with
`extendMemory`, which a proof evaluates when the offsets are numerals. Here the growth for a range
of `len` bytes from `start`, both numbers, is `memSize size (start + len)`, and its price is the
difference of `memoryGasCost` at the two sizes (`growth`); the rules for MSTORE, MLOAD, KECCAK256
and RETURN take that form. Also: the facts of memory that a write keeps, and the sizes of memory
after growths in order and their prices.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

/-- The size of memory after a range that ends at `e` is touched, from the size `size`. -/
def memSize (size e : Nat) : Nat := if e ≤ size then size else ceil32 e

/-- The price of the growth of memory from the size `size` to cover a range that ends at `e`. -/
def growth (size e : Nat) : Nat := memoryGasCost (memSize size e) - memoryGasCost size

theorem le_memSize (size e : Nat) : size ≤ memSize size e := by
  unfold memSize; split
  · exact Nat.le_refl _
  · have := le_ceil32 e; omega

theorem le_memSize' (size e : Nat) : e ≤ memSize size e := by
  unfold memSize; split
  · assumption
  · exact le_ceil32 e

theorem memSize_mod {size e : Nat} (h : size % 32 = 0) : memSize size e % 32 = 0 := by
  unfold memSize; split
  · exact h
  · exact ceil32_mod e

theorem memSize_of_le {size e : Nat} (h : e ≤ size) : memSize size e = size := by simp [memSize, h]

theorem extendMemory_w {size start len : Nat} (hmod : size % 32 = 0) (hlen : 0 < len)
    (hs : start < 2 ^ 256) (hl : len < 2 ^ 256) :
    extendMemory size [(w start, w len)] =
      ⟨growth size (start + len), memSize size (start + len) - size⟩ := by
  have hz : (w len) ≠ 0 := fun e => by
    have := congrArg BitVec.toNat e; rw [w_toNat hl] at this; simp at this; omega
  by_cases h : size < start + len
  · rw [extendMemory_of_lt hmod hz (by rw [w_toNat hs, w_toNat hl]; exact h), w_toNat hs, w_toNat hl]
    simp [growth, memSize, show ¬ start + len ≤ size by omega]
  · rw [extendMemory_of_le (by rw [w_toNat hs, w_toNat hl]; omega)]
    simp [growth, memSize, show start + len ≤ size by omega]

variable {fork : Fork} {code : ByteArray} {message : Message fork} {pc : Nat} {size : Nat}
  {facts : List (Nat × ByteArray)} {gas : Nat} {state : State.TransactionState}
  {substate : Substate} {returnData : ByteArray}

/-- MSTORE at a number. -/
theorem mstore_w {p : Nat} {value : U256} {rest : List U256} (hp : p < 2 ^ 255)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x52)
    (hgas : 3 + growth size (p + 32) ≤ gas) :
    Hoare fork (Known code message pc (w p :: value :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) rest (memSize size (p + 32))
        ((p, wordBytes value) :: keep p 32 facts)
        (gas - (3 + growth size (p + 32))) state substate
        returnData) := by
  intro evm h
  have hmod := h.2.2.1
  have he := extendMemory_w (size := size) (start := p) (len := 32) hmod (by decide) (by omega)
    (by decide)
  have h32 : (32 : U256) = w 32 := rfl
  have hr := mstore_known (start := w p) (value := value) (rest := rest) (facts := facts)
    (size := size) (state := state) (substate := substate) (returnData := returnData)
    (message := message) (gas := gas) hlt hbyte (by rw [h32, he]; exact hgas) evm h
  rw [h32, he, w_toNat (by omega)] at hr
  obtain ⟨after, hreach, hk⟩ := hr
  refine ⟨after, hreach, ?_⟩
  have := le_memSize size (p + 32)
  simpa [Nat.add_sub_cancel' this] using hk

/-- MLOAD at a number, of a fact that holds a word there. -/
theorem mload_w {p : Nat} {word : U256} {rest : List U256} (hp : p < 2 ^ 256)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x51) (hfact : (p, wordBytes word) ∈ facts)
    (hgas : 3 ≤ gas) :
    Hoare fork (Known code message pc (w p :: rest) size facts gas state substate returnData)
      (Known code message (pc + 1) (word :: rest) size facts (gas - 3) state substate
        returnData) :=
  mload_known hlt hbyte (by rw [w_toNat hp]; exact hfact) hgas

/-- KECCAK256 of a fact at a number, of its length. -/
theorem keccak_w {p n : Nat} {bytes : ByteArray} {rest : List U256} (hp : p < 2 ^ 256)
    (hn : n < 2 ^ 256) (hlt : pc < code.size) (hbyte : code[pc] = 0x20)
    (hfact : (p, bytes) ∈ facts) (hlen : bytes.size = n) (hgas : keccak256Cost (w n) ≤ gas) :
    Hoare fork (Known code message pc (w p :: w n :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) (keccak bytes :: rest) size facts
        (gas - keccak256Cost (w n)) state substate returnData) :=
  keccak256_known hlt hbyte (by rw [w_toNat hp]; exact hfact) (by rw [w_toNat hn]; exact hlen)
    hgas

/-- RETURN of a fact at a number, of its length. -/
theorem return_w {p n : Nat} {out : ByteArray} {rest : List U256} (hp : p < 2 ^ 256)
    (hn : n < 2 ^ 256) (hlt : pc < code.size) (hbyte : code[pc] = 0xf3)
    (hfact : (p, out) ∈ facts) (hlen : out.size = n) :
    Spec fork (Known code message pc (w p :: w n :: rest) size facts gas state substate
        returnData)
      (Halted false out gas state substate) :=
  return_known hlt hbyte (by rw [w_toNat hp]; exact hfact) (by rw [w_toNat hn]; exact hlen)

/-- A write keeps whole a fact of a word that ends before it starts. -/
theorem keep_cons_before {start len a : Nat} {word : U256} {facts : List (Nat × ByteArray)}
    (h : a + 32 ≤ start) :
    keep start len ((a, wordBytes word) :: facts) = (a, wordBytes word) :: keep start len facts := by
  simp [keep, outside, Apart, size_wordBytes, h]

/-- A write keeps whole a fact of a word that starts after it ends. -/
theorem keep_cons_after {start len a : Nat} {word : U256} {facts : List (Nat × ByteArray)}
    (h : start + len ≤ a) :
    keep start len ((a, wordBytes word) :: facts) = (a, wordBytes word) :: keep start len facts := by
  simp [keep, outside, Apart, size_wordBytes, h]

theorem keep_nil' {start len : Nat} : keep start len [] = [] := rfl

theorem keep_cons_lo {start len a : Nat} {B : ByteArray} {facts : List (Nat × ByteArray)}
    (h : a + B.size ≤ start) :
    keep start len ((a, B) :: facts) = (a, B) :: keep start len facts := by
  simp [keep, outside, Apart, h]

theorem keep_cons_hi {start len a : Nat} {B : ByteArray} {facts : List (Nat × ByteArray)}
    (h : start + len ≤ a) :
    keep start len ((a, B) :: facts) = (a, B) :: keep start len facts := by
  simp [keep, outside, Apart, h]

/-- A write that covers a fact of some bytes drops it. -/
theorem keep_cons_in {start len a : Nat} {B : ByteArray} {facts : List (Nat × ByteArray)}
    (h0 : 0 < B.size) (h1 : start ≤ a) (h2 : a + B.size ≤ start + len) :
    keep start len ((a, B) :: facts) = keep start len facts := by
  have hA : Apart start len (a, B) = false := by
    simp only [Apart, Bool.or_eq_false_iff, decide_eq_false_iff_not]; omega
  simp only [keep, List.flatMap_cons, outside, hA, Bool.false_eq_true, ite_false,
    show ¬ a < start by omega, show ¬ start + len < a + B.size by omega, List.nil_append]

/-- A write that covers the start of a fact keeps the fact's bytes after it. -/
theorem keep_cons_tail {start len a : Nat} {B : ByteArray} {facts : List (Nat × ByteArray)}
    (h1 : start ≤ a) (h2 : a < start + len) (h3 : start + len < a + B.size) :
    keep start len ((a, B) :: facts) =
      (start + len, memoryReadBytes B (start + len - a) (a + B.size - (start + len))) ::
        keep start len facts := by
  have hA : Apart start len (a, B) = false := by
    simp only [Apart, Bool.or_eq_false_iff, decide_eq_false_iff_not]; omega
  simp only [keep, List.flatMap_cons, outside, hA, Bool.false_eq_true, ite_false,
    show ¬ a < start by omega, show start + len < a + B.size from h3, ite_true, List.nil_append,
    List.cons_append]

/-! ## Sizes of memory after growths in order -/

theorem memSize_le_self {S E e : Nat} (h : e ≤ E) : memSize (memSize S E) e = memSize S E :=
  memSize_of_le (Nat.le_trans h (le_memSize' S E))

theorem memSize_grow {S E e : Nat} (hS : S % 32 = 0) (h : E ≤ e) :
    memSize (memSize S E) e = memSize S e := by
  unfold memSize
  by_cases hE : E ≤ S
  · simp only [hE, ite_true]
  · have hc := le_ceil32 E
    have he : ¬ e ≤ S := by omega
    simp only [hE, he, ite_false]
    by_cases hec : e ≤ ceil32 E
    · simp only [hec, ite_true]
      exact Nat.le_antisymm (ceil32_mono h)
        (by have := ceil32_mono hec; rwa [ceil32_of_mod (ceil32_mod E)] at this)
    · simp only [hec, ite_false]

theorem memSize_mono {S e e' : Nat} (h : e ≤ e') : memSize S e ≤ memSize S e' := by
  unfold memSize
  by_cases h1 : e ≤ S <;> by_cases h2 : e' ≤ S <;> simp only [h1, h2, ite_true, ite_false]
  · exact Nat.le_refl _
  · have := le_ceil32 e'; omega
  · omega
  · exact ceil32_mono h

theorem memSize_lt {S e B : Nat} (hS : S ≤ B) (he : e ≤ B) (hB : B % 32 = 0) :
    memSize S e ≤ B := by
  unfold memSize; split
  · exact hS
  · exact ceil32_le hB he

/-- Memory that covers a range ending at `e` is at most `b` bytes when `size` and `e + 31` are. -/
theorem memSize_le {size e b : Nat} (hs : size ≤ b) (he : e + 31 ≤ b) : memSize size e ≤ b := by
  unfold memSize
  split
  · exact hs
  · have : ceil32 e ≤ e + 31 := by unfold ceil32 WORD_BYTES; split <;> omega
    omega

/-- A growth of memory to at most `top` bytes is paid from the price of `top` bytes. -/
theorem growth_le {size e top : Nat} (h : memSize size e ≤ top) :
    growth size e + memoryGasCost size ≤ memoryGasCost top := by
  have h1 := memoryGasCost_mono (le_memSize size e)
  have h2 := memoryGasCost_mono h
  unfold growth
  omega

/-- A part of at most `2 ^ 16` bytes is at most 2048 words. -/
theorem wordCount_le {n : Nat} (h : n < 2 ^ 16) : wordCount n ≤ 2048 := by
  have := ceil32_le (value := n) (bound := 2 ^ 16) (by decide) (by omega)
  unfold wordCount WORD_BYTES
  omega

end BytecodeLogic
