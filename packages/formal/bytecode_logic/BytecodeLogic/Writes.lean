import BytecodeLogic.Low
import BytecodeLogic.ByteStrings

/-!
# Writes at offsets that are not numerals

Rules of MLOAD, MSTORE and CALLDATACOPY over steps monotone in gas, at offsets and lengths that
are numbers: inside memory of a size that is not a numeral (`mstore_inGA`, `calldatacopy_inGA`),
growing memory (`calldatacopy_wGA`), and within a bound `B` on the size of memory (`mstore_bGA`,
`calldatacopy_bGA`), which name the size and the gas after the write (`Grown`). `ekeep` computes
the facts that a write keeps.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork} {code : ByteArray} {message : Message fork} {pc : Nat} {size : Nat}
  {facts : List (Nat × ByteArray)} {gas : Nat} {state : State.TransactionState}
  {substate : Substate} {returnData : ByteArray}

/-! ## Rules at numbers -/

/-- MLOAD at a number, of a fact that holds a word there. -/
theorem mload_wGA {p : Nat} {word : U256} {rest : List U256} (hp : p < 2 ^ 256)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x51) (hfact : (p, wordBytes word) ∈ facts)
    (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (w p :: rest) size facts gas state substate returnData)
      (Known code message (pc + 1) (word :: rest) size facts (gas - 3) state substate
        returnData) :=
  mload_knownGA hlt hbyte (by rw [w_toNat hp]; exact hfact) hgas

/-- CALLDATACOPY of some bytes to a number. -/
theorem calldatacopy_wGA {start off len : Nat} {rest : List U256} (hz : 0 < len)
    (hs : start < 2 ^ 255) (ho : off < 2 ^ 256) (hl : len < 2 ^ 255)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x37)
    (hgas : 3 + 3 * wordCount len + growth size (start + len) ≤ gas) :
    HoareGA fork (Known code message pc (w start :: w off :: w len :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest (memSize size (start + len))
        ((start, ⟨(bufferRead message.data off len).toArray⟩) :: keep start len facts)
        (gas - (3 + 3 * wordCount len + growth size (start + len))) state substate
        returnData) := by
  intro evm h
  have hmod := h.2.2.1
  have he := extendMemory_w (size := size) (start := start) (len := len) hmod hz (by omega)
    (by omega)
  have hnz : (w len) ≠ 0 := fun e => by
    have := congrArg BitVec.toNat e; rw [w_toNat (by omega)] at this; simp at this; omega
  have hr := calldatacopy_knownGA (start := w start) (offset := w off) (length := w len)
    (rest := rest) (facts := facts) (size := size) (state := state) (substate := substate)
    (returnData := returnData) (message := message) (gas := gas) hlt hbyte hnz
    (by rw [he, w_toNat (by omega)]; exact hgas) evm h
  rw [he, w_toNat (by omega), w_toNat ho, w_toNat (by omega)] at hr
  obtain ⟨after, hreach, hk⟩ := hr
  refine ⟨after, hreach, ?_⟩
  have := le_memSize size (start + len)
  simpa [Nat.add_sub_cancel' this] using hk

/-- CALLDATACOPY of no bytes changes no memory. -/
theorem calldatacopy_zeroGA {start off : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x37) (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (start :: off :: 0 :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest size facts (gas - 3) state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  have hext : extendMemory evm.memory.size [(start, (0 : U256))] = ⟨0, 0⟩ :=
    extendMemory_of_length_eq_zero _ _
  obtain ⟨after, hreach, hat'⟩ := calldatacopyGA (size := 0) hlt hbyte
    (by rw [hext]; simp [wordCount, ceil32, WORD_BYTES]; omega) evm hat
  rw [hext] at hat'
  have hw : memoryWrite (memoryExtend evm.memory 0) start.toNat
      ⟨(bufferRead message.data off.toNat (0 : U256).toNat).toArray⟩ = evm.memory := by
    rw [memoryExtend_zero]
    unfold memoryWrite
    rw [ite_eq_left (by rw [show (0 : U256).toNat = 0 from rfl, size_bufferRead])]
  have hc : 3 + 3 * wordCount (0 : U256).toNat + 0 = 3 := by
    simp [wordCount, ceil32, WORD_BYTES]
  dsimp only at hat'
  rw [hw, hc] at hat'
  have hm := hat'.2.2.2.2.2.1
  exact ⟨after, hreach, by rw [hm]; exact hat', by rw [hm]; exact hsize, hmod,
    by rw [hm]; exact hall⟩

/-- MLOAD of the word at `p + 32` whose last 28 bytes are the first 28 bytes of the word `0x60`
at `p + 36`: a word whose low 28 bytes are zero, whatever memory holds at `p + 32` to `p + 36`. -/
theorem mload_sel {p : Nat} {rest : List U256} {Q : Evm fork Nat → Prop} (hp : p + 64 < 2 ^ 256)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x51)
    (hfact : (p + 36, wordBytes 96#256) ∈ facts) (hgas : 3 ≤ gas)
    (next : ∀ X : U256,
      bitwiseAnd (26959946667150639794667015087019630673637144422540572481103610249215#256) X = 0 →
      HoareGA fork (Known code message (pc + 1) (X :: rest) size facts (gas - 3) state substate
        returnData) Q) :
    HoareGA fork (Known code message pc (w (p + 32) :: rest) size facts gas state substate
      returnData) Q := by
  intro evm h
  have h96 := h.2.2.2 _ hfact
  have hs96 := h96.1
  rw [size_wordBytes] at hs96
  have h4 := (holds_self evm.memory).read (offset := p + 32) (length := 4) (by omega)
  rw [Nat.zero_add] at h4
  have hs4 : (memoryReadBytes evm.memory (p + 32) 4).size = 4 := size_memoryReadBytes (by omega)
  have h36 := h4.append (more := wordBytes 96#256) (by rw [hs4]; exact h96)
  have hW := h36.read (offset := 0) (length := 32)
    (by rw [ByteArray.size_append, hs4, size_wordBytes]; omega)
  rw [Nat.add_zero] at hW
  have hWs : (memoryReadBytes (memoryReadBytes evm.memory (p + 32) 4 ++ wordBytes 96#256) 0
      32).size = 32 := size_memoryReadBytes (by rw [ByteArray.size_append, hs4, size_wordBytes]; omega)
  rw [← memoryReadBytes_of_size hWs, ← wordBytes_loadWord (by omega)] at hW
  have hk : Known code message pc (w (p + 32) :: rest) size
      ((p + 32, wordBytes (loadWord (memoryReadBytes (memoryReadBytes evm.memory (p + 32) 4 ++
        wordBytes 96#256) 0 32) 0 32)) :: facts) gas state substate returnData evm :=
    ⟨h.1, h.2.1, h.2.2.1, fun f hf => by
      rcases List.mem_cons.mp hf with rfl | hf
      · exact hW
      · exact h.2.2.2 f hf⟩
  exact Triple.seq (Triple.consequence (mload_wGA (by omega) hlt hbyte List.mem_cons_self hgas)
    (fun _ h => h) (fun _ h => h.mono fun f hf => List.mem_cons_of_mem _ hf))
    (next _ (low28_zero _ hs4)) evm hk

/-- MSTORE of a word inside memory. -/
theorem mstore_inGA {start value : U256} {rest : List U256} (hlt : pc < code.size)
    (hbyte : code[pc] = 0x52) (hin : start.toNat + 32 ≤ size) (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (start :: value :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) rest size ((start.toNat, wordBytes value) :: keep start.toNat 32 facts)
        (gas - 3) state substate returnData) := by
  have he : extendMemory size [(start, (32 : U256))] = ⟨0, 0⟩ := extendMemory_of_le hin
  have h := mstore_knownGA (start := start) (value := value) (rest := rest) (facts := facts)
    (size := size) (state := state) (substate := substate) (returnData := returnData)
    (message := message) (gas := gas) hlt hbyte (by rw [he]; exact hgas)
  rw [he] at h
  simpa using h

/-- CALLDATACOPY of some bytes inside memory. -/
theorem calldatacopy_inGA {start offset length : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x37) (hz : length ≠ 0)
    (hin : start.toNat + length.toNat ≤ size)
    (hgas : 3 + 3 * wordCount length.toNat ≤ gas) :
    HoareGA fork (Known code message pc (start :: offset :: length :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest size
        ((start.toNat, ⟨(bufferRead message.data offset.toNat length.toNat).toArray⟩) ::
          keep start.toNat length.toNat facts)
        (gas - (3 + 3 * wordCount length.toNat)) state substate returnData) := by
  have he : extendMemory size [(start, length)] = ⟨0, 0⟩ := extendMemory_of_le hin
  have h := calldatacopy_knownGA (start := start) (offset := offset) (length := length)
    (rest := rest) (facts := facts) (size := size) (state := state) (substate := substate)
    (returnData := returnData) (message := message) (gas := gas) hlt hbyte hz
    (by rw [he]; exact hgas)
  rw [he] at h
  simpa using h

/-! ## Growth within a bound

A run whose memory stays within `B` bytes pays at most `memoryGasCost B` for all its growths.
The rules below name the size `S'` and the gas `g'` after a write that may grow memory, with
`g' + memoryGasCost S'` the gas and the price of memory before, less the price of the opcode:
the gas of later steps then follows by linear arithmetic. -/

/-- The size and the gas after a write that may grow memory from `S` to `memSize S e`. -/
def Grown (B S e g cost S' g' : Nat) : Prop :=
  S' = memSize S e ∧ S ≤ S' ∧ S' ≤ B ∧ e ≤ S' ∧ S' % 32 = 0 ∧
    memoryGasCost S ≤ memoryGasCost S' ∧ memoryGasCost S' ≤ memoryGasCost B ∧
    g' + memoryGasCost S' + cost = g + memoryGasCost S

theorem grown {B S e g cost : Nat} (hS : S % 32 = 0) (hSB : S ≤ B) (heB : e ≤ B)
    (hB : B % 32 = 0) (hg : cost + memoryGasCost B ≤ g + memoryGasCost S) :
    cost + growth S e ≤ g ∧
      Grown B S e g cost (memSize S e) (g - (cost + growth S e)) := by
  have h1 := le_memSize S e
  have h2 := le_memSize' S e
  have h3 := memSize_lt hSB heB hB
  have m1 := memoryGasCost_mono h1
  have m2 := memoryGasCost_mono h3
  unfold growth
  exact ⟨by omega, rfl, h1, h3, h2, memSize_mod hS, m1, m2, by omega⟩

/-- MSTORE at a number, within the bound `B`. -/
theorem mstore_bGA {B p : Nat} {value : U256} {rest : List U256} {Q : Evm fork Nat → Prop}
    (hp : p < 2 ^ 255) (hlt : pc < code.size) (hbyte : code[pc] = 0x52)
    (hSB : size ≤ B) (heB : p + 32 ≤ B) (hB : B % 32 = 0)
    (hg : 3 + memoryGasCost B ≤ gas + memoryGasCost size)
    (next : ∀ S' g', Grown B size (p + 32) gas 3 S' g' →
      HoareGA fork (Known code message (pc + 1) rest S' ((p, wordBytes value) :: keep p 32 facts)
        g' state substate returnData) Q) :
    HoareGA fork (Known code message pc (w p :: value :: rest) size facts gas state substate
        returnData) Q := by
  intro evm h
  obtain ⟨hc, hG⟩ := grown h.2.2.1 hSB heB hB hg
  exact Triple.seq (mstore_wGA hp hlt hbyte hc) (next _ _ hG) evm h

/-- CALLDATACOPY of some bytes to a number, within the bound `B`. -/
theorem calldatacopy_bGA {B start off len : Nat} {rest : List U256} {Q : Evm fork Nat → Prop}
    (hz : 0 < len) (hs : start < 2 ^ 255) (ho : off < 2 ^ 256) (hl : len < 2 ^ 255)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x37)
    (hSB : size ≤ B) (heB : start + len ≤ B) (hB : B % 32 = 0)
    (hg : 3 + 3 * wordCount len + memoryGasCost B ≤ gas + memoryGasCost size)
    (next : ∀ S' g', Grown B size (start + len) gas (3 + 3 * wordCount len) S' g' →
      HoareGA fork (Known code message (pc + 1) rest S'
        ((start, ⟨(bufferRead message.data off len).toArray⟩) :: keep start len facts)
        g' state substate returnData) Q) :
    HoareGA fork (Known code message pc (w start :: w off :: w len :: rest) size facts gas state
        substate returnData) Q := by
  intro evm h
  obtain ⟨hc, hG⟩ := grown h.2.2.1 hSB heB hB hg
  exact Triple.seq (calldatacopy_wGA hz hs ho hl hlt hbyte hc) (next _ _ hG) evm h

/-! ## Tactics -/

/-- The facts that a write keeps, where linear arithmetic decides each one. -/
macro "ekeep" : tactic => `(tactic| simp (disch := (first | omega | (simp only [size_wordBytes,
    size_bufferRead, size_zeros, ByteArray.size_append, size_memoryReadBytes, padded]; omega))) only
    [keep_cons_lo, keep_cons_hi, keep_cons_in, keep_cons_tail, keep_nil', size_wordBytes,
      Nat.reduceAdd])

end BytecodeLogic
