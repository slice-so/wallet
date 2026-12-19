import BytecodeLogic.Writes

/-!
# Copying code and memory at numeric offsets

The source of MCOPY lies within one known range. Reading it before writing the destination
also covers overlapping copies. Only the destination can grow memory.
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

/-- CODECOPY is monotone in gas. -/
theorem runMono_codecopy :
    RunMono (fork := fork) fun evm => copyToMemory OPCODE_CODECOPY_BASE evm.code evm := by
  intro evm k
  rcases hs : evm.stack with ⟨_ | ⟨x, _ | ⟨y, _ | ⟨z, rest⟩⟩⟩, hp⟩
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [copyToMemory, popWord, Stack.pop, hs, bind, Except.bind]
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [copyToMemory, popWord, Stack.pop, hs, bind, Except.bind, pure, Except.pure]
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [copyToMemory, popWord, Stack.pop, hs, bind, Except.bind, pure, Except.pure]
  · have h : evm.stack.val = x :: y :: z :: rest := by rw [hs]
    dsimp only
    rw [copyToMemory_cons h, copyToMemory_cons (evm := addGas k evm) h]
    exact follows_map_charge fun _ => rfl

theorem noAbort_codecopy (evm : Evm fork Nat) :
    NoAbort (copyToMemory OPCODE_CODECOPY_BASE evm.code evm) :=
  NoAbort.bind (errorsMeet_popWord _) fun _ =>
    NoAbort.bind (errorsMeet_popWord _) fun _ =>
      NoAbort.bind (errorsMeet_popWord _) fun _ =>
        NoAbort.bind (errorsMeet_chargeGasAndMemory _ _ _) fun _ => NoAbort.ok _

theorem codecopyGA {memory : ByteArray} {start offset size : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x39)
    (hgas : 3 + 3 * wordCount size.toNat + (extendMemory memory.size [(start, size)]).cost ≤
      gas) :
    HoareGA fork (At code message pc (start :: offset :: size :: rest) memory gas state substate
        returnData)
      (At code message (pc + 1) rest
        (memoryWrite (memoryExtend memory (extendMemory memory.size [(start, size)]).expandBy)
          start.toNat ⟨(bufferRead code offset.toNat size.toNat).toArray⟩)
        (gas - (3 + 3 * wordCount size.toNat + (extendMemory memory.size [(start, size)]).cost))
        state substate returnData) := by
  apply At.ruleGA hlt hbyte (ofByte_of_decode (op := .codecopy) rfl (Fork.frontier_le _))
    instruction_codecopy runMono_codecopy noAbort_codecopy
  rintro evm ⟨hcode, hj, hm, hpc, hst, hmem, hg, hrun, herr, hout, hs, hss, hrd⟩
  have hword : OPCODE_COPY_PER_WORD = 3 := rfl
  have hbase : OPCODE_CODECOPY_BASE = 3 := rfl
  rw [copyToMemory_cons hst, hcode]
  dsimp only
  rw [hword, hbase, hmem, hg, charge_nat hgas]
  exact ⟨_, rfl, rfl, hj, hm, by simp [hpc], rfl, rfl, rfl, hrun, herr, hout, hs, hss, hrd⟩

theorem codecopy_knownGA {start offset length : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x39) (hz : length ≠ 0)
    (hgas : 3 + 3 * wordCount length.toNat + (extendMemory size [(start, length)]).cost ≤ gas) :
    HoareGA fork (Known code message pc (start :: offset :: length :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest (size + (extendMemory size [(start, length)]).expandBy)
        ((start.toNat, ⟨(bufferRead code offset.toNat length.toNat).toArray⟩) ::
          keep start.toNat length.toNat facts)
        (gas - (3 + 3 * wordCount length.toNat + (extendMemory size [(start, length)]).cost))
        state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  rw [← hsize] at hgas
  obtain ⟨after, hreach, hat'⟩ := codecopyGA hlt hbyte hgas evm hat
  rw [hsize] at hat'
  exact ⟨after, hreach, known_of_write hz (size_bufferRead _ _ _) (List.mem_singleton_self _)
    hsize hmod hall hat'⟩

/-- CODECOPY of some bytes to a number. -/
theorem codecopy_wGA {start off len : Nat} {rest : List U256} (hz : 0 < len)
    (hs : start < 2 ^ 255) (ho : off < 2 ^ 256) (hl : len < 2 ^ 255)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x39)
    (hgas : 3 + 3 * wordCount len + growth size (start + len) ≤ gas) :
    HoareGA fork (Known code message pc (w start :: w off :: w len :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest (memSize size (start + len))
        ((start, ⟨(bufferRead code off len).toArray⟩) :: keep start len facts)
        (gas - (3 + 3 * wordCount len + growth size (start + len))) state substate
        returnData) := by
  intro evm h
  have hmod := h.2.2.1
  have he := extendMemory_w (size := size) (start := start) (len := len) hmod hz (by omega)
    (by omega)
  have hnz : (w len) ≠ 0 := fun e => by
    have := congrArg BitVec.toNat e; rw [w_toNat (by omega)] at this; simp at this; omega
  have hr := codecopy_knownGA (start := w start) (offset := w off) (length := w len)
    (rest := rest) (facts := facts) (size := size) (state := state) (substate := substate)
    (returnData := returnData) (message := message) (gas := gas) hlt hbyte hnz
    (by rw [he, w_toNat (by omega)]; exact hgas) evm h
  rw [he, w_toNat (by omega), w_toNat ho, w_toNat (by omega)] at hr
  obtain ⟨after, hreach, hk⟩ := hr
  refine ⟨after, hreach, ?_⟩
  have := le_memSize size (start + len)
  simpa [Nat.add_sub_cancel' this] using hk

/-- MCOPY is monotone in gas. -/
theorem runMono_mcopy :
    RunMono (fork := fork) mcopyStep := by
  intro evm k
  rcases hs : evm.stack with ⟨_ | ⟨x, _ | ⟨y, _ | ⟨z, rest⟩⟩⟩, hp⟩
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [mcopyStep, popWord, Stack.pop, hs, bind, Except.bind]
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [mcopyStep, popWord, Stack.pop, hs, bind, Except.bind, pure, Except.pure]
  · refine .inl (.inl ⟨.stackUnderflow, ?_⟩)
    simp [mcopyStep, popWord, Stack.pop, hs, bind, Except.bind, pure, Except.pure]
  · have h : evm.stack.val = x :: y :: z :: rest := by rw [hs]
    rw [mcopyStep_cons h, mcopyStep_cons (evm := addGas k evm) h]
    exact follows_map_charge fun _ => rfl

theorem noAbort_mcopy (evm : Evm fork Nat) :
    NoAbort (mcopyStep evm) :=
  NoAbort.bind (errorsMeet_popWord _) fun _ =>
    NoAbort.bind (errorsMeet_popWord _) fun _ =>
      NoAbort.bind (errorsMeet_popWord _) fun _ =>
        NoAbort.bind (errorsMeet_chargeGasAndMemory _ _ _) fun _ => NoAbort.ok _

theorem mcopyGA {memory : ByteArray}
    (hfork : .dencun ≤ fork)
    {destination source length : U256} {rest : List U256}
    (hlt : pc < code.size)
    (hbyte : code[pc] = 0x5e)
    (hgas : 3 + 3 * wordCount length.toNat +
      (extendMemory memory.size [(source, length), (destination, length)]).cost ≤ gas) :
    HoareGA fork (At code message pc (destination :: source :: length :: rest) memory gas state
        substate returnData)
      (At code message (pc + 1) rest
        (memoryWrite (memoryExtend memory
            (extendMemory memory.size [(source, length), (destination, length)]).expandBy)
          destination.toNat
          (memoryReadBytes (memoryExtend memory
            (extendMemory memory.size [(source, length), (destination, length)]).expandBy)
            source.toNat length.toNat))
        (gas - (3 + 3 * wordCount length.toNat +
          (extendMemory memory.size [(source, length), (destination, length)]).cost))
        state substate returnData) := by
  apply At.ruleGA hlt hbyte (ofByte_of_decode (op := .mcopy) rfl hfork) instruction_mcopy
    runMono_mcopy noAbort_mcopy
  rintro evm ⟨hcode, hj, hm, hpc, hst, hmem, hg, hrun, herr, hout, hs, hss, hrd⟩
  subst hmem hg
  have hcost : OPCODE_MCOPY_BASE = 3 := rfl
  have hword : OPCODE_COPY_PER_WORD = 3 := rfl
  rw [mcopyStep_cons hst]
  dsimp only
  rw [hcost, hword, charge_nat hgas]
  exact ⟨_, rfl, hcode, hj, hm, by simp [hpc], rfl, rfl, rfl, hrun, herr, hout, hs, hss, hrd⟩

/-- MCOPY from a range determined by the facts, including a subrange of a larger fact. -/
theorem mcopy_wGA (hfork : .dencun ≤ fork) {dst src len : Nat} {bytes : ByteArray}
    {rest : List U256} (hz : 0 < len) (hd : dst < 2 ^ 256) (hs : src < 2 ^ 256)
    (hl : len < 2 ^ 256) (hlt : pc < code.size) (hbyte : code[pc] = 0x5e)
    (hread : ∀ mem, HoldsAll mem facts → Holds mem src bytes) (hlen : bytes.size = len)
    (hgas : 3 + 3 * wordCount len + growth size (dst + len) ≤ gas) :
    HoareGA fork (Known code message pc (w dst :: w src :: w len :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest (memSize size (dst + len))
        ((dst, bytes) :: keep dst len facts)
        (gas - (3 + 3 * wordCount len + growth size (dst + len))) state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  have hold := hread _ hall
  have fit := hold.1
  rw [hsize, hlen] at fit
  have hnz : w len ≠ 0 := fun e => by
    have := congrArg BitVec.toNat e
    rw [w_toNat hl] at this
    simp at this
    omega
  have he : extendMemory size [(w src, w len), (w dst, w len)] =
      ⟨growth size (dst + len), memSize size (dst + len) - size⟩ := by
    rw [extendMemory, ite_eq_right hnz, w_toNat hs, w_toNat hl]
    exact (ite_eq_left (ceil32_mono fit)).trans (extendMemory_w hmod hz hd hl)
  obtain ⟨after, hreach, hat'⟩ := mcopyGA hfork hlt hbyte (destination := w dst)
    (source := w src) (length := w len)
    (by rw [hsize, he, w_toNat hl]; exact hgas) evm hat
  have read (n : Nat) :
      memoryReadBytes (memoryExtend evm.memory n) (w src).toNat (w len).toNat = bytes := by
    rw [w_toNat hs, w_toNat hl, ← hlen]
    exact (hold.memoryExtend n).2
  rw [read, hsize] at hat'
  have hk := known_of_write (start := w dst)
    (ranges := [(w src, w len), (w dst, w len)]) hnz (by rw [w_toNat hl]; exact hlen)
    (by simp) hsize hmod hall hat'
  rw [he, w_toNat hd, w_toNat hl] at hk
  exact ⟨after, hreach, by simpa [Nat.add_sub_cancel' (le_memSize size (dst + len))] using hk⟩

/-- The subrange of a single fact read by MCOPY. -/
theorem copy_read {base src len : Nat} {data : ByteArray} (hf : (base, data) ∈ facts)
    (hs : base ≤ src) (he : src + len ≤ base + data.size) :
    ∀ mem, HoldsAll mem facts → Holds mem src (memoryReadBytes data (src - base) len) := by
  intro mem hall
  have hold : Holds mem base data := hall _ hf
  have h := hold.read (offset := src - base) (length := len) (by omega)
  rwa [Nat.add_sub_of_le hs] at h

/-- Successive writes ending at increasing addresses pay the growth once. -/
theorem growth_add {s a b : Nat} (hm : s % 32 = 0) (hab : a ≤ b) :
    growth s a + growth (memSize s a) b = growth s b := by
  have := memoryGasCost_mono (le_memSize s a)
  have := memoryGasCost_mono (memSize_mono (S := s) hab)
  unfold growth
  rw [memSize_grow hm hab]
  omega

/-- Every fact disjoint from the destination stays in its place. -/
theorem keep_all_apart {a n : Nat}
    (h : ∀ q ∈ facts, q.1 + q.2.size ≤ a ∨ a + n ≤ q.1) : keep a n facts = facts := by
  induction facts with
  | nil => rfl
  | cons q qs ih =>
    have ha : Apart a n q = true := by simpa [Apart] using h q List.mem_cons_self
    have ht := ih fun r hr => h r (List.mem_cons_of_mem _ hr)
    simp only [keep, List.flatMap_cons, outside, ha, ite_true, List.singleton_append]
    exact congrArg (q :: ·) ht

/-- The CODECOPY rule over ordinary steps. -/
theorem codecopy_w {start off len : Nat} {rest : List U256} (hz : 0 < len)
    (hs : start < 2 ^ 255) (ho : off < 2 ^ 256) (hl : len < 2 ^ 255)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x39)
    (hgas : 3 + 3 * wordCount len + growth size (start + len) ≤ gas) :
    Hoare fork (Known code message pc (w start :: w off :: w len :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest (memSize size (start + len))
        ((start, ⟨(bufferRead code off len).toArray⟩) :: keep start len facts)
        (gas - (3 + 3 * wordCount len + growth size (start + len))) state substate
        returnData) :=
  (codecopy_wGA hz hs ho hl hlt hbyte hgas).toG.toHoare

/-- The MCOPY rule over ordinary steps. -/
theorem mcopy_w (hfork : .dencun ≤ fork) {dst src len : Nat} {bytes : ByteArray}
    {rest : List U256} (hz : 0 < len) (hd : dst < 2 ^ 256) (hs : src < 2 ^ 256)
    (hl : len < 2 ^ 256) (hlt : pc < code.size) (hbyte : code[pc] = 0x5e)
    (hread : ∀ mem, HoldsAll mem facts → Holds mem src bytes) (hlen : bytes.size = len)
    (hgas : 3 + 3 * wordCount len + growth size (dst + len) ≤ gas) :
    Hoare fork (Known code message pc (w dst :: w src :: w len :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest (memSize size (dst + len))
        ((dst, bytes) :: keep dst len facts)
        (gas - (3 + 3 * wordCount len + growth size (dst + len))) state substate returnData) :=
  (mcopy_wGA hfork hz hd hs hl hlt hbyte hread hlen hgas).toG.toHoare

/-- A zero-length CODECOPY leaves memory unchanged even beyond its end. -/
theorem codecopy_zeroGA {start off : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x39) (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (start :: off :: 0 :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest size facts (gas - 3) state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  have hext : extendMemory evm.memory.size [(start, (0 : U256))] = ⟨0, 0⟩ :=
    extendMemory_of_length_eq_zero _ _
  obtain ⟨after, hreach, hat'⟩ := codecopyGA (size := 0) hlt hbyte
    (by rw [hext]; simp [wordCount, ceil32, WORD_BYTES]; omega) evm hat
  rw [hext] at hat'
  have hw : memoryWrite (memoryExtend evm.memory 0) start.toNat
      ⟨(bufferRead code off.toNat (0 : U256).toNat).toArray⟩ = evm.memory := by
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

/-- A zero-length MCOPY leaves both ranges untouched. -/
theorem mcopy_zeroGA (hfork : .dencun ≤ fork) {start off : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x5e) (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (start :: off :: 0 :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest size facts (gas - 3) state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  have hext : extendMemory evm.memory.size [(off, 0), (start, 0)] = ⟨0, 0⟩ :=
    by rw [extendMemory_cons_zero, extendMemory_of_length_eq_zero]
  obtain ⟨after, hreach, hat'⟩ := mcopyGA hfork (length := 0) hlt hbyte
    (by rw [hext]; simp [wordCount, ceil32, WORD_BYTES]; omega) evm hat
  rw [hext] at hat'
  have hw : memoryWrite (memoryExtend evm.memory 0) start.toNat
      (memoryReadBytes (memoryExtend evm.memory 0) off.toNat (0 : U256).toNat) = evm.memory := by
    rw [memoryExtend_zero]
    unfold memoryWrite
    rw [ite_eq_left (by rfl)]
  have hc : 3 + 3 * wordCount (0 : U256).toNat + 0 = 3 := by
    simp [wordCount, ceil32, WORD_BYTES]
  dsimp only at hat'
  rw [hw, hc] at hat'
  have hm := hat'.2.2.2.2.2.1
  exact ⟨after, hreach, by rw [hm]; exact hat', by rw [hm]; exact hsize, hmod,
    by rw [hm]; exact hall⟩

/-- The zero-length CODECOPY rule over ordinary steps. -/
theorem codecopy_zero {start off : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x39) (hgas : 3 ≤ gas) :
    Hoare fork (Known code message pc (start :: off :: 0 :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest size facts (gas - 3) state substate returnData) :=
  (codecopy_zeroGA hlt hbyte hgas).toG.toHoare

/-- The zero-length MCOPY rule over ordinary steps. -/
theorem mcopy_zero (hfork : .dencun ≤ fork) {start off : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x5e) (hgas : 3 ≤ gas) :
    Hoare fork (Known code message pc (start :: off :: 0 :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest size facts (gas - 3) state substate returnData) :=
  (mcopy_zeroGA hfork hlt hbyte hgas).toG.toHoare

end BytecodeLogic
