import BytecodeLogic.Memory

/-!
# Runs with any gas

EthLib's rules over steps from frames that are monotone in gas and never abort with less gas
(`HoareGA`) say how the same run goes with less gas: each step fails, halting the frame with an
error, or gives the same frame with less gas. `HoareGA.low` states that for triples: from a frame
with less gas than a frame of the precondition, the steps reach a frame with less gas than one of
the postcondition, or a frame that stopped with an error (`Failed`).

The rules here are those of `Known` frames (`Memory.lean`) over these steps. `evm_stepGA` runs one
opcode by them, as EthLib's `evm_step` does by its rules, and `evm_stepKGA` runs one opcode of a
`Known` frame; both take the definitions of the code to unfold, as EthLib's tactics do.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork}

/-! ## Frames with less gas -/

/-- The frame is a frame of `P` with less gas. -/
def Low (P : Evm fork Nat → Prop) (evm : Evm fork Nat) : Prop := ∃ k, P (addGas k evm)

/-- The frame stopped with an error. -/
def Failed (evm : Evm fork Nat) : Prop := evm.running = false ∧ evm.error ≠ none

theorem Low.of {P : Evm fork Nat → Prop} {evm : Evm fork Nat} (h : P evm) : Low P evm :=
  ⟨0, by simpa using h⟩

private theorem low_reaches {hi z : Evm fork Nat} (hr : Reaches (StepGA fork) hi z) :
    ∀ k low, hi = addGas k low →
      ∃ after, Reaches (Step fork) low after ∧ (z = addGas k after ∨ Failed after) := by
  induction hr with
  | refl => exact fun k low h => ⟨low, .refl _, .inl h⟩
  | step hs _ ih =>
    rintro k low rfl
    obtain ⟨⟨hstep, mono⟩, never⟩ := hs
    have running : low.running = true := by simpa using hstep.running
    have hna := never k low rfl
    rcases mono k low rfl with (⟨e, he⟩ | ⟨b, hb, hbr, hbe⟩) | ⟨b, hb, hh⟩
    · have ha : e.aborts = false := by
        rw [he] at hna
        exact hna e rfl
      exact ⟨_, .single (Step.halt running he ha), .inr ⟨rfl, by simp [exceptionalHalt]⟩⟩
    · exact ⟨b, .single (Step.next running hb), .inr ⟨hbr, hbe⟩⟩
    · cases hstep with
      | next _ hn =>
        rw [hh] at hn
        cases hn
        obtain ⟨after, hreach, hz⟩ := ih k b rfl
        exact ⟨after, .step (Step.next running hb) hreach, hz⟩
      | halt _ hn _ =>
        rw [hh] at hn
        cases hn

/-- From a frame with less gas than one of the precondition, the steps reach a frame with less gas
than one of the postcondition, or a frame that stopped with an error. -/
theorem HoareGA.low {P Q : Evm fork Nat → Prop} (h : HoareGA fork P Q) :
    Hoare fork (Low P) (fun evm => Low Q evm ∨ Failed evm) := by
  rintro low ⟨k, hp⟩
  obtain ⟨z, hr, hq⟩ := h _ hp
  obtain ⟨after, hreach, hz | hf⟩ := low_reaches hr k low rfl
  · exact ⟨after, hreach, .inl ⟨k, hz ▸ hq⟩⟩
  · exact ⟨after, hreach, .inr hf⟩

variable {code : ByteArray} {message : Message fork} {pc : Nat} {stack : List U256}
  {size : Nat} {facts : List (Nat × ByteArray)} {gas : Nat} {state : State.TransactionState}
  {substate : Substate} {returnData : ByteArray}

/-- A known frame with less gas is the known frame with that gas. -/
theorem Known.of_addGas {k : Nat} {evm : Evm fork Nat}
    (h : Known code message pc stack size facts gas state substate returnData (addGas k evm)) :
    k ≤ gas ∧ Known code message pc stack size facts (gas - k) state substate returnData evm := by
  obtain ⟨⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13⟩, hs, hm, hall⟩ := h
  simp only [gas_addGas] at h7
  exact ⟨by omega, ⟨h1, h2, h3, h4, h5, h6, by omega, h8, h9, h10, h11, h12, h13⟩, hs, hm, hall⟩

/-- A known frame with some gas, the gas left unnamed. -/
def KnownAny (code : ByteArray) (message : Message fork) (pc : Nat) (stack : List U256)
    (size : Nat) (facts : List (Nat × ByteArray)) (state : State.TransactionState)
    (substate : Substate) (returnData : ByteArray) (evm : Evm fork Nat) : Prop :=
  ∃ gas, Known code message pc stack size facts gas state substate returnData evm

theorem Known.addGas {k : Nat} {evm : Evm fork Nat}
    (h : Known code message pc stack size facts gas state substate returnData evm) :
    Known code message pc stack size facts (gas + k) state substate returnData (addGas k evm) := by
  obtain ⟨⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13⟩, hs, hm, hall⟩ := h
  exact ⟨⟨h1, h2, h3, h4, h5, h6, by simp [h7], h8, h9, h10, h11, h12, h13⟩, hs, hm, hall⟩

/-- A segment whose triple holds from every gas above a threshold runs from any gas: it reaches its
end with some gas, or stops with an error. -/
theorem known_any {pc' : Nat} {stack' : List U256} {size' : Nat}
    {facts' : List (Nat × ByteArray)} {state' : State.TransactionState} {substate' : Substate}
    {returnData' : ByteArray} {cost : Nat}
    (h : ∀ g, cost ≤ g → HoareGA fork (Known code message pc stack size facts g state substate
      returnData) (Known code message pc' stack' size' facts' (g - cost) state' substate'
      returnData')) :
    Hoare fork (KnownAny code message pc stack size facts state substate returnData)
      (fun evm => KnownAny code message pc' stack' size' facts' state' substate' returnData' evm ∨
        Failed evm) := by
  rintro evm ⟨g, hk⟩
  obtain ⟨after, hreach, ⟨k, hq⟩ | hf⟩ := HoareGA.low (h (g + cost) (by omega)) evm
    ⟨cost, Known.addGas hk⟩
  · exact ⟨after, hreach, .inl ⟨_, (Known.of_addGas hq).2⟩⟩
  · exact ⟨after, hreach, .inr hf⟩

/-! ## The rules of known frames -/

/-- A rule that keeps memory, for every memory, keeps the size and every fact. -/
theorem Known.of_atGA {pc' : Nat} {stack' : List U256} {gas' : Nat}
    {state' : State.TransactionState} {substate' : Substate} {returnData' : ByteArray}
    (h : ∀ memory, HoareGA fork (At code message pc stack memory gas state substate returnData)
      (At code message pc' stack' memory gas' state' substate' returnData')) :
    HoareGA fork (Known code message pc stack size facts gas state substate returnData)
      (Known code message pc' stack' size facts gas' state' substate' returnData') := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  obtain ⟨after, hreach, hat'⟩ := h evm.memory evm hat
  have hm : after.memory = evm.memory := hat'.2.2.2.2.2.1
  exact ⟨after, hreach, by rw [hm]; exact hat', by rw [hm]; exact hsize, hmod,
    by rw [hm]; exact hall⟩

theorem mstore_knownGA {start value : U256} {rest : List U256} (hlt : pc < code.size)
    (hbyte : code[pc] = 0x52) (hgas : 3 + (extendMemory size [(start, 32)]).cost ≤ gas) :
    HoareGA fork (Known code message pc (start :: value :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) rest (size + (extendMemory size [(start, 32)]).expandBy)
        ((start.toNat, wordBytes value) :: keep start.toNat 32 facts)
        (gas - (3 + (extendMemory size [(start, 32)]).cost)) state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  rw [← hsize] at hgas
  obtain ⟨after, hreach, hat'⟩ := mstoreGA hlt hbyte hgas evm hat
  rw [hsize] at hat'
  exact ⟨after, hreach,
    known_of_write (by decide) (size_wordBytes value) (List.mem_singleton_self _)
      hsize hmod hall hat'⟩

theorem mload_knownGA {start word : U256} {rest : List U256} (hlt : pc < code.size)
    (hbyte : code[pc] = 0x51) (hfact : (start.toNat, wordBytes word) ∈ facts)
    (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (start :: rest) size facts gas state substate returnData)
      (Known code message (pc + 1) (word :: rest) size facts (gas - 3) state substate
        returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  have hold := hall _ hfact
  have hext : extendMemory evm.memory.size [(start, (32 : U256))] = ⟨0, 0⟩ :=
    extendMemory_of_le (by have := hold.1; rw [size_wordBytes] at this; exact this)
  obtain ⟨after, hreach, hat'⟩ := mloadGA (fork := fork) hlt hbyte
    (by rw [hext]; dsimp only; omega) evm hat
  rw [hext] at hat'
  dsimp only at hat'
  rw [memoryExtend_zero, hold.loadWord, Nat.add_zero] at hat'
  have hm := hat'.2.2.2.2.2.1
  exact ⟨after, hreach, by rw [hm]; exact hat', by rw [hm]; exact hsize, hmod,
    by rw [hm]; exact hall⟩

theorem mload_known_readGA {start : U256} {bytes : ByteArray} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x51)
    (hread : readFacts facts start.toNat 32 = some bytes) (hgas : 3 ≤ gas) :
    HoareGA fork (Known code message pc (start :: rest) size facts gas state substate returnData)
      (Known code message (pc + 1) (loadWord bytes 0 32 :: rest) size facts (gas - 3) state
        substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  obtain ⟨hold, hlen⟩ := holds_readFacts hall hread
  have hext : extendMemory evm.memory.size [(start, (32 : U256))] = ⟨0, 0⟩ :=
    extendMemory_of_le (by have := hold.1; rw [hlen] at this; exact this)
  obtain ⟨after, hreach, hat'⟩ := mloadGA (fork := fork) hlt hbyte
    (by rw [hext]; dsimp only; omega) evm hat
  rw [hext] at hat'
  dsimp only at hat'
  have hbytes := hold.2
  rw [hlen] at hbytes
  rw [memoryExtend_zero, hbytes, Nat.add_zero] at hat'
  have hm := hat'.2.2.2.2.2.1
  exact ⟨after, hreach, by rw [hm]; exact hat', by rw [hm]; exact hsize, hmod,
    by rw [hm]; exact hall⟩

theorem return_knownGA {start length : U256} {out : ByteArray} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0xf3) (hfact : (start.toNat, out) ∈ facts)
    (hlen : out.size = length.toNat) :
    SpecGA fork (Known code message pc (start :: length :: rest) size facts gas state substate
        returnData)
      (Halted false out gas state substate) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  have hold := hall _ hfact
  have hext : extendMemory evm.memory.size [(start, length)] = ⟨0, 0⟩ :=
    extendMemory_of_le (by rw [← hlen]; exact hold.1)
  obtain ⟨after, hreach, halted, hq⟩ := returnGA (fork := fork) hlt hbyte
    (by rw [hext]; exact Nat.zero_le _) evm hat
  rw [hext] at hq
  dsimp only at hq
  rw [memoryExtend_zero, ← hlen, hold.2, Nat.sub_zero] at hq
  exact ⟨after, hreach, halted, hq⟩

theorem keccak256_knownGA {start length : U256} {bytes : ByteArray} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x20) (hfact : (start.toNat, bytes) ∈ facts)
    (hlen : bytes.size = length.toNat) (hgas : keccak256Cost length ≤ gas) :
    HoareGA fork (Known code message pc (start :: length :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) (keccak bytes :: rest) size facts
        (gas - keccak256Cost length) state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  have hold := hall _ hfact
  have hext : extendMemory evm.memory.size [(start, length)] = ⟨0, 0⟩ :=
    extendMemory_of_le (by rw [← hlen]; exact hold.1)
  obtain ⟨after, hreach, hat'⟩ := keccak256GA (fork := fork) hlt hbyte
    (by rw [hext]; dsimp only; omega) evm hat
  rw [hext] at hat'
  dsimp only at hat'
  rw [memoryExtend_zero, ← hlen, hold.2, Nat.add_zero] at hat'
  have hm := hat'.2.2.2.2.2.1
  exact ⟨after, hreach, by rw [hm]; exact hat', by rw [hm]; exact hsize, hmod,
    by rw [hm]; exact hall⟩

theorem keccak256_known_readGA {start length : U256} {bytes : ByteArray} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x20)
    (hread : readFacts facts start.toNat length.toNat = some bytes)
    (hgas : keccak256Cost length ≤ gas) :
    HoareGA fork (Known code message pc (start :: length :: rest) size facts gas state substate
        returnData)
      (Known code message (pc + 1) (keccak bytes :: rest) size facts
        (gas - keccak256Cost length) state substate returnData) := by
  rintro evm hk
  have hk' := hk.readFacts hread
  have hlen := (holds_readFacts hk.2.2.2 hread).2
  obtain ⟨after, hreach, hat', hsize, hmod, hall⟩ :=
    keccak256_knownGA hlt hbyte List.mem_cons_self hlen hgas evm hk'
  exact ⟨after, hreach, hat', hsize, hmod, fun fact hf => hall fact (List.mem_cons_of_mem _ hf)⟩

/-- CALLDATACOPY is monotone in gas. -/
theorem runMono_calldatacopy :
    RunMono (fork := fork) fun evm => copyToMemory OPCODE_CALLDATACOPY_BASE evm.message.data evm := by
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

theorem noAbort_calldatacopy (evm : Evm fork Nat) :
    NoAbort (copyToMemory OPCODE_CALLDATACOPY_BASE evm.message.data evm) :=
  NoAbort.bind (errorsMeet_popWord _) fun _ =>
    NoAbort.bind (errorsMeet_popWord _) fun _ =>
      NoAbort.bind (errorsMeet_popWord _) fun _ =>
        NoAbort.bind (errorsMeet_chargeGasAndMemory _ _ _) fun _ => NoAbort.ok _

theorem calldatacopyGA {memory : ByteArray} {start offset size : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x37)
    (hgas : 3 + 3 * wordCount size.toNat + (extendMemory memory.size [(start, size)]).cost ≤
      gas) :
    HoareGA fork (At code message pc (start :: offset :: size :: rest) memory gas state substate
        returnData)
      (At code message (pc + 1) rest
        (memoryWrite (memoryExtend memory (extendMemory memory.size [(start, size)]).expandBy)
          start.toNat ⟨(bufferRead message.data offset.toNat size.toNat).toArray⟩)
        (gas - (3 + 3 * wordCount size.toNat + (extendMemory memory.size [(start, size)]).cost))
        state substate returnData) := by
  apply At.ruleGA hlt hbyte (ofByte_of_decode (op := .calldatacopy) rfl (Fork.frontier_le _))
    instruction_calldatacopy runMono_calldatacopy noAbort_calldatacopy
  rintro evm ⟨hcode, hj, hm, hpc, hst, hmem, hg, hrun, herr, hout, hs, hss, hrd⟩
  have hword : OPCODE_COPY_PER_WORD = 3 := rfl
  have hbase : OPCODE_CALLDATACOPY_BASE = 3 := rfl
  rw [copyToMemory_cons hst, hm]
  dsimp only
  rw [hword, hbase, hmem, hg, charge_nat hgas]
  exact ⟨_, rfl, hcode, hj, rfl, by simp [hpc], rfl, rfl, rfl, hrun, herr, hout, hs, hss, hrd⟩

theorem calldatacopy_knownGA {start offset length : U256} {rest : List U256}
    (hlt : pc < code.size) (hbyte : code[pc] = 0x37) (hz : length ≠ 0)
    (hgas : 3 + 3 * wordCount length.toNat + (extendMemory size [(start, length)]).cost ≤ gas) :
    HoareGA fork (Known code message pc (start :: offset :: length :: rest) size facts gas state
        substate returnData)
      (Known code message (pc + 1) rest (size + (extendMemory size [(start, length)]).expandBy)
        ((start.toNat, ⟨(bufferRead message.data offset.toNat length.toNat).toArray⟩) ::
          keep start.toNat length.toNat facts)
        (gas - (3 + 3 * wordCount length.toNat + (extendMemory size [(start, length)]).cost))
        state substate returnData) := by
  rintro evm ⟨hat, hsize, hmod, hall⟩
  rw [← hsize] at hgas
  obtain ⟨after, hreach, hat'⟩ := calldatacopyGA hlt hbyte hgas evm hat
  rw [hsize] at hat'
  exact ⟨after, hreach, known_of_write hz (size_bufferRead _ _ _) (List.mem_singleton_self _)
    hsize hmod hall hat'⟩

/-! ## The tactic -/

open Lean.Parser.Tactic in
/-- Runs the opcode at the program counter of a frame of the code by its rule over steps from
frames monotone in gas that never abort with less gas, as `evm_step` does with EthLib's rules. -/
syntax "evm_stepGA" " [" simpLemma,* "]" : tactic

macro_rules
  | `(tactic| evm_stepGA [$ls,*]) => `(tactic| ((first
      | (refine' Triple.seq (push_of_decodeGA ?lt ?op ?dec ?n ?word ?gas ?room) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case dec => rfl
         case n => decide
         case word => evm_code [$ls,*]
         case gas => evm_gas
         case room => evm_room)
      | (refine' Triple.seq (push0GA ?fork ?lt ?op ?gas ?room) ?next
         case fork => evm_fork
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_gas
         case room => evm_room)
      | (refine' Triple.seq (binaryGA ?lt ?op ?dec ?run ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case dec => refine ofByte_of_decode rfl ?_; evm_fork
         case run => exact instruction_of_stackOnlyStep rfl
         case gas => evm_gas)
      | (refine' Triple.seq (dup_of_decodeGA ?lt ?op ?dec ?x ?gas ?room) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case dec => rfl
         case x => rfl
         case gas => evm_gas
         case room => evm_room)
      | (refine' Triple.seq (swap_of_decodeGA ?lt ?op ?dec ?x ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case dec => rfl
         case x => rfl
         case gas => evm_gas)
      | (refine' Triple.seq (popGA ?lt ?op ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_gas)
      | (refine' Triple.seq (unaryGA ?lt ?op ?dec ?run ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case dec => refine ofByte_of_decode rfl ?_; evm_fork
         case run => exact instruction_of_stackOnlyStep rfl
         case gas => evm_gas)
      | (refine' Triple.seq (ternaryGA ?lt ?op ?dec ?run ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case dec => refine ofByte_of_decode rfl ?_; evm_fork
         case run => exact instruction_of_stackOnlyStep rfl
         case gas => evm_gas)
      | (refine' Triple.seq (jumpdestGA ?lt ?op ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_gas)
      | (refine' Triple.seq (calldataloadGA ?lt ?op ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_gas)
      | (refine' Triple.seq (jumpGA ?lt ?op ?gas ?dest) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_gas
         case dest => evm_dest [$ls,*])
      | (refine' Triple.seq (jumpi_takenGA ?lt ?op ?gas ?nz ?dest) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_gas
         case nz => first | evm_decide | with_reducible assumption
         case dest => evm_dest [$ls,*])
      | (refine' Triple.seq (jumpi_of_eq_zeroGA ?lt ?op ?gas ?zero) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_gas
         case zero => first | evm_decide | with_reducible assumption)
      | (refine' Triple.seq (push_of_readFrameGA ?lt ?op ?dec ?run ?word ?gas ?room) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case dec => refine ofByte_of_decode rfl ?_; evm_fork
         case run => rfl
         case word => intro _ hc hm hp hmem; (try simp only [hc, hm, hp, hmem]); rfl
         case gas => evm_gas
         case room => evm_room)
      | fail "no rule of a step applies to the opcode at the program counter") <;> evm_tidy))

open Lean.Parser.Tactic in
/-- `evm_stepK` over steps from frames monotone in gas that never abort with less gas. -/
syntax "evm_stepKGA" " [" simpLemma,* "]" : tactic

macro_rules
  | `(tactic| evm_stepKGA [$ls,*]) => `(tactic| ((try unfold SpecGA) <;> (first
      | (refine' Triple.seq (mstore_knownGA ?lt ?op ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case gas => evm_memGas)
      | (refine' Triple.seq (mload_knownGA ?lt ?op ?fact ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case fact => evm_fact
         case gas => evm_gas)
      | (refine' Triple.seq (mload_known_readGA ?lt ?op ?read ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case read => evm_read
         case gas => evm_gas)
      | (refine' Triple.seq (keccak256_knownGA ?lt ?op ?fact ?len ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case fact => evm_fact
         case len => evm_size
         case gas => evm_memGas)
      | (refine' Triple.seq (keccak256_known_readGA ?lt ?op ?read ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case read => evm_read
         case gas => evm_memGas)
      | (refine' Triple.seq (calldatacopy_knownGA ?lt ?op ?nz ?gas) ?next
         case lt => evm_code [$ls,*]
         case op => evm_code [$ls,*]
         case nz => evm_decide
         case gas => evm_memGas)
      | (refine' Triple.seq (Known.of_atGA fun _ => ?step) ?next
         case step => (evm_stepGA [$ls,*]) <;> exact Triple.of_imp fun _ h => h)
      | fail "no rule of a step applies to the opcode at the program counter")
      <;> evm_tidyK))

/-- `wstep` over steps monotone in gas. -/
theorem mstore_wGA {p : Nat} {value : U256} {rest : List U256} (hp : p < 2 ^ 255)
    (hlt : pc < code.size) (hbyte : code[pc] = 0x52)
    (hgas : 3 + growth size (p + 32) ≤ gas) :
    HoareGA fork (Known code message pc (w p :: value :: rest) size facts gas state substate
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
  have hr := mstore_knownGA (start := w p) (value := value) (rest := rest) (facts := facts)
    (size := size) (state := state) (substate := substate) (returnData := returnData)
    (message := message) (gas := gas) hlt hbyte (by rw [h32, he]; exact hgas) evm h
  rw [h32, he, w_toNat (by omega)] at hr
  obtain ⟨after, hreach, hk⟩ := hr
  refine ⟨after, hreach, ?_⟩
  have := le_memSize size (p + 32)
  simpa [Nat.add_sub_cancel' this] using hk

end BytecodeLogic
