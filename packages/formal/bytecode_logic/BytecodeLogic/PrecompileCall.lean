import BytecodeLogic.Precompile
import BytecodeLogic.Frames
import BytecodeLogic.Messages
import BytecodeLogic.StaticLogs

/-!
# STATICCALL to a precompile

Both ranges fit in memory. An empty result preserves all facts. Other results preserve
facts outside the bytes copied. The gas bound includes the limit on forwarded gas. A call that
succeeds keeps the logs of the substate it starts from.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts

variable {fork : Fork} {message : Message fork} {state : TransactionState} {sub : Substate}
  {code rd input output : ByteArray} {pc size g price : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)} {G to a n b k : U256}

/-- The output buffer and all facts unaffected by the copy. -/
def callFacts (b k : U256) (output : ByteArray) (facts : List (Nat × ByteArray)) :=
  let bytes := output.extract 0 (min k.toNat output.size)
  if bytes.size = 0 then facts else (b.toNat, bytes) :: facts.filter (Apart b.toNat bytes.size)

private theorem copyFacts {memory : ByteArray} (hall : HoldsAll memory facts)
    (fit : b.toNat + k.toNat ≤ memory.size) :
    HoldsAll (memoryWrite memory b.toNat (output.extract 0 (min k.toNat output.size)))
      (callFacts b k output facts) := by
  unfold callFacts
  dsimp only
  split
  · rename_i h
    simpa only [memoryWrite, h, ite_true] using hall
  · exact holdsAll_memoryWrite (by simp only [ByteArray.size_extract]; omega) hall

private theorem noGrowth (hi : a.toNat + n.toNat ≤ size) (ho : b.toNat + k.toNat ≤ size) :
    extendMemory size [(a, n), (b, k)] = ⟨0, 0⟩ := by
  refine extendMemory_eq_zero _ _ fun q hq => .inr ?_
  simp only [List.mem_cons, List.mem_nil_iff, or_false] at hq
  rcases hq with rfl | rfl
  · exact ceil32_mono hi
  · exact ceil32_mono ho

private theorem readyCode (hp : PrecompileReady message state (toAddressMasked to)) :
    state.getCode (state.getAccount (toAddressMasked to)).codeHash = .ok .empty := by
  rw [hp.2]
  simp [TransactionState.getCode]

/-- A successful call with a specified gas request, charging the access and the price. -/
theorem precompileCall_on (hf : .shapella ≤ fork) (hlt : pc < code.size)
    (hb : code[pc] = 0xfa) (hp : PrecompileReady message state (toAddressMasked to))
    (ha : Precompiles.isPrecompile fork (toAddressMasked to).toU256.toNat = true)
    (hin : (a.toNat, input) ∈ facts) (hn : input.size = n.toNat)
    (hi : a.toNat + n.toNat ≤ size) (ho : b.toNat + k.toNat ≤ size)
    (hc : (Precompiles.price fork (toAddressMasked to).toU256.toNat input).getD 0 = price)
    (hr : ∀ gas, price ≤ gas →
      Precompiles.run fork (toAddressMasked to).toU256.toNat input gas = some (.ok output))
    (hd : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)) ≤ g)
    (hs : price ≤ (messageCallGas fork 0 G.toNat g 0
      (callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)))).subCall) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known code message pc (G :: to :: a :: n :: b :: k :: rest) size facts g state sub rd)
      (fun after => ∃ st ss, ReadsAs st state ∧ ss.logs = sub.logs ∧
        Known code message (pc + 1) (1 :: rest) size (callFacts b k output facts)
          (g - (callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)) + price))
          st ss output after) := by
  intro bound runner meets evm h within
  have berlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hf
  have paris : ¬fork < .paris := fun h => absurd (Nat.lt_of_le_of_lt hf h) (by decide)
  obtain ⟨hat, hm, hmod, hall⟩ := h
  have ext := noGrowth hi ho
  rw [← hm] at ext ho
  have data := (hall _ hin).2
  simp only [hn] at data
  have hu := callKindPrecompile_on (kind := .staticcall) (message := message)
    (memory := evm.memory) (gas := g) (substate := sub) (returnData := rd) (asked := G)
    (to := to) (inputStart := a) (inputSize := n) (outputStart := b) (outputSize := k)
    (rest := rest) (output := output) berlin hlt hb
    (ofByte_of_decode rfl (Nat.le_trans (by decide) hf)) instruction_staticcall
    (messageInstruction_staticcall (Nat.le_trans (by decide) hf)) (readyCode hp)
    (fun _ => delegatedAddress_empty) hd (by rw [ext]; exact hg) hp.1 ha
  simp only [ext, memoryExtend_zero, data, hc] at hu
  obtain ⟨after, reach, post⟩ := hu (hr _ hs) bound runner meets evm hat within
  refine ⟨after, reach, post.imp_left ?_⟩
  rintro ⟨caller, msg, sends, hat2⟩
  simp only [incorporateChild_eq, startFrame, startState, paris, ite_false, Option.isNone_none,
    ite_true, sends.1, routeState] at hat2
  have eq : g - ((messageCallGas fork 0 G.toNat g 0
      (callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)))).cost + 0) +
      ((messageCallGas fork 0 G.toNat g 0
      (callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)))).subCall -
        price) =
      g - (callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)) + price) := by
    rw [cost_call]
    have tw : fork ≥ Fork.tangerineWhistle := Nat.le_trans (by decide) berlin
    simp only [messageCallGas, messageCallGasUsing, tw, Nat.add_zero, Nat.sub_zero, hg,
      and_self, ↓reduceIte, maxMessageCallGas] at hs ⊢
    omega
  rw [eq] at hat2
  refine ⟨_, _, ((ReadsAs.refl state).recordAccountRead _).recordAccountRead _,
    by simp [Substate.child, Substate.empty, sends.2.1, routeSub],
    known_of_at' hat2 ?_ hmod (copyFacts hall ho)⟩
  rw [size_memoryWrite (by simp only [ByteArray.size_extract]; omega), hm]

variable {bound : Nat} {runChild : MessageRunner fork Nat bound} {Q : Evm fork Nat → Prop}

/-- At any gas, a returning STATICCALL succeeds or leaves zero and no return data. -/
theorem precompileCall_safe (meets : Meets RunsPrecompile runChild)
    (hf : .shapella ≤ fork) (hlt : pc < code.size)
    (hb : code[pc] = 0xfa) (hp : PrecompileReady message state (toAddressMasked to))
    (ha : Precompiles.isPrecompile fork (toAddressMasked to).toU256.toNat = true)
    (hin : (a.toNat, input) ∈ facts) (hn : input.size = n.toNat)
    (hi : a.toNat + n.toNat ≤ size) (ho : b.toNat + k.toNat ≤ size)
    (hc : (Precompiles.price fork (toAddressMasked to).toU256.toNat input).getD 0 = price)
    (hr : ∀ gas, price ≤ gas →
      Precompiles.run fork (toAddressMasked to).toU256.toNat input gas = some (.ok output))
    (ok : ∀ (gas : Nat) (st : TransactionState) (ss : Substate) (e : Evm fork Nat),
      ReadsAs st state → ss.logs = sub.logs →
      Known code message (pc + 1) (1 :: rest) size (callFacts b k output facts)
        gas st ss output e → Safe bound runChild Q e)
    (fail : ∀ gas st ss e, ReadsAs st state →
      Known code message (pc + 1) (0 :: rest) size facts gas st ss .empty e →
        Safe bound runChild Q e)
    {evm : Evm fork Nat}
    (h : Known code message pc (G :: to :: a :: n :: b :: k :: rest) size facts g state sub rd
      evm) :
    Safe bound runChild Q evm := by
  have hberlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hf
  have hparis : ¬fork < .paris := fun h => absurd (Nat.lt_of_le_of_lt hf h) (by decide)
  by_cases enough :
      callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)) ≤ g ∧
      message.depth + 1 ≤ STACK_DEPTH_LIMIT ∧ price ≤ (messageCallGas fork 0 G.toNat g 0
        (callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)))).subCall
  · refine Safe.of_hoareUnder (precompileCall_on hf hlt hb hp ha hin hn hi ho hc hr
      enough.2.1 enough.1 enough.2.2).toUnder meets ?_ h
    rintro e ⟨st, ss, reads, logs, hk⟩
    exact ok _ _ _ _ reads logs hk
  obtain ⟨hat, hmsize, hmod, hall⟩ := h
  have hext := noGrowth hi ho
  rw [← hmsize] at hext
  have data := (hall _ hin).2
  simp only [hn] at data
  have hcode := readyCode hp
  have hat' := hat
  obtain ⟨hcod, hj, hm, hpc, hst, hmem, hg, hrun, herr, hout, hs, hss, hrd⟩ := hat'
  have hstep : step fork evm = callStep .staticcall evm :=
    step_of_messageInstruction (by rw [hcod, hpc]; exact hlt)
      (by simp only [hcod, hpc, hb]; exact ofByte_of_decode rfl (Nat.le_trans (by decide) hf))
      instruction_staticcall (messageInstruction_staticcall (Nat.le_trans (by decide) hf))
  have hst' : evm.stack.val = G :: to :: ((if CallKind.staticcall.sendsValue then [0] else []) ++
      a :: n :: b :: k :: rest) := hst
  have hcode' : evm.state.getCode (evm.state.getAccount (toAddressMasked to)).codeHash =
      .ok .empty := by rw [hs]; exact hcode
  have hroute : Routes fork evm.state .empty none := fun _ => delegatedAddress_empty
  have hreads : ReadsAs ((state.recordAccountRead (toAddressMasked to)).recordAccountRead
      message.currentTarget) state :=
    ((ReadsAs.refl state).recordAccountRead _).recordAccountRead _
  by_cases hlow : g < callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses))
  · have hfail := callStep_fails_of_routes (kind := .staticcall) hberlin hst' hcode' hroute
      (by rw [hext, hss, hg]; simp only [routeCost]; omega)
    rcases hfail with ⟨e, he⟩ | ⟨next, hnxt, hbr, hbe⟩
    · exact Safe.of_step_error hrun (by rw [hstep, he])
    · exact Safe.of_stepBy (.step (.next hrun (by rw [hstep, hnxt])))
        (Safe.of_failed ⟨hbr, hbe⟩)
  have hgas := Nat.le_of_not_lt hlow
  by_cases hdeep : STACK_DEPTH_LIMIT < message.depth + 1
  · obtain ⟨after, hstep', a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13⟩ :=
      callStep_deep_none (kind := .staticcall) hberlin hst' hcode' hroute (by rw [hm]; exact hdeep)
        (by rw [hext, hss, hg]; simpa using hgas)
    refine Safe.of_stepBy (.step (.next hrun (by rw [hstep, hstep'])))
      (fail after.gas after.state after.substate after ?_ ?_)
    · rw [a12, hs, hm]; exact hreads
    · refine ⟨⟨a1.trans hcod, a2.trans hj, a3.trans hm, by rw [a4, hpc], a5, rfl, rfl,
        a6.trans hrun, a7.trans herr, a8.trans hout, rfl, rfl, a9⟩, ?_, hmod,
        by rw [a10, hext, memoryExtend_zero]; exact hall⟩
      rw [a10, hext, memoryExtend_zero, hmsize]
  have hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT := Nat.le_of_not_lt hdeep
  have hgas' : callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)) +
      (extendMemory evm.memory.size [(a, n), (b, k)]).cost ≤ g := by
    rw [hext]; exact hgas
  have low : ¬price ≤ (messageCallGas fork 0 G.toNat g 0
      (callBaseCost fork (decide (toAddressMasked to ∉ sub.accessedAddresses)))).subCall :=
    fun h => enough ⟨hgas, hdepth, h⟩
  have hu := callKindPrecompile_fails (kind := .staticcall) (code := code) (message := message)
      (pc := pc) (memory := evm.memory) (gas := g) (state := state) (substate := sub)
      (returnData := rd) (asked := G) (to := to) (inputStart := a) (inputSize := n)
      (outputStart := b) (outputSize := k) (rest := rest)
      (mapped := toAddressMasked to) hberlin
      (fun _ _ _ h => h) hlt hb (ofByte_of_decode rfl (Nat.le_trans (by decide) hf))
      instruction_staticcall (messageInstruction_staticcall (Nat.le_trans (by decide) hf)) hcode
      (fun _ => delegatedAddress_empty) hdepth rfl hgas' hp.1 ha
  simp only [hext, memoryExtend_zero, data, hc] at hu
  refine Safe.of_hoareUnder (hu (.inr (by omega))) meets ?_ hat
  rintro after ⟨caller, msg, sends, hat2⟩
  simp only [incorporateChild_eq, rollbackOnError, exceptionalHalt, startFrame, startState,
    hparis, ite_false, Option.isSome_some, ite_true, Option.isNone_some, sends.1, routeState,
    restoreTxState_self] at hat2
  rw [show memoryWrite evm.memory b.toNat .empty = evm.memory by simp [memoryWrite]] at hat2
  exact fail _ _ _ after hreads (known_of_at' hat2 hmsize hmod hall)

/-- GAS, from any gas: it pushes some word, or the frame stops with an error. -/
theorem gas_safe (hlt : pc < code.size) (hbyte : code[pc] = 0x5a)
    {message : Message fork} {stack : List U256} {facts : List (Nat × ByteArray)}
    {g : Nat} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {Q : Evm fork Nat → Prop} (hstack : stack.length < STACK_LIMIT)
    {size : Nat} (hnext : ∀ (G : U256) g' evm,
      Known code message (pc + 1) (G :: stack) size facts g'
      state substate rd evm → Safe bound runChild Q evm)
    {evm : Evm fork Nat} (h : Known code message pc stack size facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  by_cases hg : 2 ≤ g
  · exact Safe.of_hoare (Known.of_at fun _ => gas_rule hlt hbyte hg hstack)
      (fun e he => hnext _ _ e he) h
  · refine Safe.of_hoare (gas_short (op := .gas) hlt hbyte (ofByte_of_decode rfl
      (Fork.frontier_le _)) (by evm_halts_frame)
      (by simp only [Op.constantGas, OPCODE_GAS, BASE]; omega))
      (fun e he => ?_) h.1
    obtain ⟨hr, x, -, hf⟩ := he
    exact Safe.of_failed ⟨hr, by rw [hf.2.1]; simp⟩

/-- A call supplies its actual message, initial state and output. -/
def WordAnswer (top : Message fork) (start : TransactionState) (verifier : Nat)
    (data out : ByteArray) (ok : Bool) : Prop :=
  ∃ (msg : Message fork) (state : TransactionState) (substate : Substate) (child : Evm fork Nat),
    VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg ∧
    ReadsAs state start ∧
    (processMessage fork msg state substate).map Subtype.val = .ok child ∧
    child.error.isNone = ok ∧ child.output = out

/-- The output word of a STATICCALL and the exact bytes copied. A call that succeeds leaves the
logs of the substate `initial` that it starts from. -/
def WordCallEnd (program : ByteArray) (atPc : Nat) (top : Message fork) (start : TransactionState)
    (v : Nat) (data : ByteArray) (rest : List U256) (size off : Nat)
    (facts : List (Nat × ByteArray)) (memory : ByteArray) (initial : Substate)
    (e : Evm fork Nat) : Prop :=
  ∃ (gas : Nat) (st : TransactionState) (ss : Substate) (out : ByteArray) (ok : Bool),
    Known program top (atPc + 1) ((if ok then 1 else 0) :: rest) size
      ((off, wordBytes (loadWord e.memory off 32)) :: facts) gas st ss out e ∧
    ReadsAs st start ∧ (ok = true → ss.logs = initial.logs) ∧
    e.memory = memoryWrite memory off (out.extract 0 (min 32 out.size)) ∧
    ((ok = false ∧ out = .empty) ∨ WordAnswer top start v data out ok)

private theorem wordHeld {memory : ByteArray} {off : Nat} (h : off + 32 ≤ memory.size) :
    Holds memory off (wordBytes (loadWord memory off 32)) := by
  rw [wordBytes_loadWord_eq_bufferBytes, ← memoryReadBytes_eq_bufferBytes h]
  exact ⟨by rw [size_memoryReadBytes h]; exact h, by rw [size_memoryReadBytes h]⟩

/-- A STATICCALL with a one-word output, including calls to ordinary code and delegates. -/
theorem wordCall_safe {program : ByteArray} {atPc off : Nat} (hlt : atPc < program.size)
    (hbyte : program[atPc] = 0xfa)
    (hfork : .shapella ≤ fork) (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {message : Message fork} {start : TransactionState}
    {v p len size G : Nat} {D : ByteArray} {ask : U256} {rest : List U256}
    {kept facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} {evm : Evm fork Nat}
    (hsize : size < 2 ^ 64) (hp : p + len ≤ size) (h32 : off + 32 ≤ size)
    (hfact : (p, D) ∈ facts) (hD : D.size = len)
    (hfar : ∀ f ∈ kept, f ∈ facts ∧ (off + 32 ≤ f.1 ∨ f.1 + f.2.size ≤ off))
    (hreads : ReadsAs state start)
    (hpost : ∀ e, WordCallEnd program atPc message start v D rest size off kept
      evm.memory substate e → Safe bound runChild Q e)
    (hk : Known program message atPc (ask :: w v :: w p :: w len :: w off :: 32#256 :: rest)
      size facts G state substate rd evm) :
    Safe bound runChild Q evm := by
  have hberlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hfork
  have hbyz : Fork.byzantium ≤ fork := Nat.le_trans (by decide) hfork
  have hparis : Fork.paris ≤ fork := Nat.le_trans (by decide) hfork
  have hdec : Op.ofByte fork (0xfa : UInt8) = some .staticcall := ofByte_of_decode rfl hbyz
  obtain ⟨hat, hsz, hmod, hall⟩ := hk
  obtain ⟨hc, hj, hm, hpc, hst, -, hg, hrun, herr, hout, hs, hss, hrd⟩ := hat
  have hstep : step fork evm = callStep .staticcall evm :=
    step_of_messageInstruction (by rw [hc, hpc]; exact hlt)
      (by simp only [hc, hpc, hbyte]; exact hdec)
      instruction_staticcall (messageInstruction_staticcall hbyz)
  have hst' : evm.stack.val = ask :: w v :: ((if CallKind.staticcall.sendsValue then [0] else []) ++
      w p :: w len :: w off :: 32#256 :: rest) := hst
  have hpw : (w p).toNat = p := w_toNat (by omega)
  have hlw : (w len).toNat = len := w_toNat (by omega)
  have hext : extendMemory size [(w p, w len), (w off, 32#256)] = ⟨0, 0⟩ :=
    extendMemory_eq_zero _ _ fun q hq => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl
      · exact .inr (ceil32_le (ceil32_mod size) (Nat.le_trans (by rw [hpw, hlw]; omega)
          (le_ceil32 size)))
      · exact .inr (ceil32_le (ceil32_mod size)
          (Nat.le_trans (by rw [w_toNat (by omega)]; exact h32) (le_ceil32 size)))
  have hcodeE : evm.state.getCode (evm.state.getAccount (toAddressMasked (w v))).codeHash =
      state.getCode (state.getAccount (toAddressMasked (w v))).codeHash := by rw [hs]
  rcases hcodeA : state.getCode (state.getAccount (toAddressMasked (w v))).codeHash with e | code
  · exact Safe.of_stepFails hrun hstep
      (callStep_fails_of_missing_account hst' hberlin (by rw [hcodeE]; exact hcodeA))
  have main : ∀ route, Routes fork state code route → Safe bound runChild Q evm := by
    intro route hroute
    have hcode' : evm.state.getCode (evm.state.getAccount (toAddressMasked (w v))).codeHash =
        .ok code := by rw [hcodeE]; exact hcodeA
    have hroute' : Routes fork evm.state code route := by rw [hs]; exact hroute
    have hgrowth : extendMemory evm.memory.size [(w p, w len), (w off, 32#256)] = ⟨0, 0⟩ := by
      rw [hsz]; exact hext
    by_cases hgas :
        callBaseCost fork (decide (toAddressMasked (w v) ∉ substate.accessedAddresses)) +
        routeCost fork (substate.accessedAddresses.insert (toAddressMasked (w v))) route ≤ G
    · by_cases hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT
      · obtain ⟨stack, hstack, hcall⟩ := callStep_child_of_routes hberlin hst' hcode' hroute'
          (by rw [hm]; exact hdepth) (by rw [hgrowth, hss, hg]; dsimp only; omega)
        rw [← hstep] at hcall
        dsimp only at hcall
        refine Safe.of_call hrun hcall ?_ meets ?_
        · simp only [stack_callerFrame, hstack]
          have := evm.stack.property
          rw [hst] at this
          simp at this ⊢
          omega
        intro child hruns after a1 a2 a3 a4 a5 a6 a8 a9 ao a10 a11 a12
        simp only [code_callerFrame, validJumpDestinations_callerFrame, message_callerFrame,
          pc_callerFrame, stack_callerFrame, memory_callerFrame, running_callerFrame,
          error_callerFrame, output_callerFrame, hstack, hgrowth, memoryExtend_zero]
          at a1 a2 a3 a4 a5 a6 a8 a9 ao
        rw [show (w off).toNat = off from w_toNat (by omega),
          show BitVec.toNat (32#256) = 32 from rfl] at a6
        generalize hCaller : callerFrame (Meter := Nat) _ _ = caller at hruns a11
        generalize hMsg : callMessage (Meter := Nat) _ _ _ _ _ caller = msg at hruns
        have hcs : caller.state = (routeState (state.recordAccountRead (toAddressMasked (w v)))
            route).recordAccountRead message.currentTarget := by
          rw [← hCaller, state_callerFrame]; simp [hs, hm]
        have hcallerReads : ReadsAs caller.state start := by
          rw [hcs]; exact readsAs_routeState hreads _ _ route
        rcases hruns with ht | hpm
        · rw [← hMsg] at ht; simp [callMessage] at ht
        have hdataD : memoryReadBytes evm.memory p len = D := by
          have := (hall _ hfact).2; rwa [hD] at this
        have hVM : VerifierMessage message caller.state (toAddressMasked (BitVec.ofNat 256 v)) D
            msg := by
          refine ⟨code, route, ?_, hroute.congr fun x => by rw [hcs, getCode_routeState], ?_⟩
          · rw [hcs, getCode_routeState]; exact hcodeA
          · rw [← hMsg, ← hCaller, hgrowth]
            simp [callMessage, hm, hpw, hlw, memoryExtend_zero, hdataD]
        have hstatic : StaticMessage caller.state msg := by
          refine ⟨by rw [← hMsg]; simp [callMessage], by rw [← hMsg]; simp [callMessage], ?_,
            by rw [← hMsg]; simp [callMessage]⟩
          intro hne hempty
          rw [← hMsg] at hne hempty
          simp [callMessage] at hne hempty
          rw [hcs, getAccount_routeState] at hempty
          rw [hempty] at hcodeA
          have hce : code = .empty := by
            simp [TransactionState.getCode] at hcodeA; exact hcodeA.symm
          subst hce
          rcases route with _ | ⟨d, c'⟩
          · exact hne rfl
          · exact absurd hroute.2.1 (by simp [delegatedAddress_empty])
        obtain ⟨ended, hdo, hended⟩ := EthLib.Base.map_ok_iff.mp hpm
        have hchild : ReadsAs child.state start := by
          rw [← hended]
          exact (processMessage_readsAs_static hparis hstatic hdo).trans hcallerReads
        have hW : (child.output.extract 0 (min 32 child.output.size)).size ≤ 32 := by
          simp; omega
        have hfit : off + (child.output.extract 0 (min 32 child.output.size)).size ≤
            evm.memory.size := by rw [hsz]; omega
        have hsize' : after.memory.size = size := by
          rw [a6, size_memoryWrite hfit, hsz]
        have logEq : after.substate.logs = substate.logs := by
          have childLogs := staticMessageLogs hparis hstatic hpm
          have callerLogs : caller.substate.logs = substate.logs := by
            rw [← hCaller]
            cases route <;> simp [callerFrame, recordAccountRead, routeSub, hss]
          rw [a11, incorporateChild]
          split <;> simp [childLogs, Substate.child, Substate.empty, callerLogs]
        apply hpost
        refine ⟨after.gas, after.state, after.substate, after.returnData, child.error.isNone,
          ⟨⟨a1.trans hc, a2.trans hj, a3.trans hm, by rw [a4, hpc], a5, rfl, rfl, a8.trans hrun,
            a9.trans herr, ao.trans hout, rfl, rfl, rfl⟩, hsize', hmod, ?_⟩,
          by rw [a10]; exact hchild, fun _ => logEq, by rw [a12]; exact a6, ?_⟩
        · intro f hf
          rcases List.mem_cons.mp hf with rfl | hf
          · exact wordHeld (by rw [hsize']; exact h32)
          · rw [a6]
            obtain ⟨hmem, hap⟩ := hfar f hf
            exact holdsAll_memoryWrite hfit hall f (List.mem_cons_of_mem _
              (List.mem_filter.mpr ⟨hmem, by simp [Apart]; omega⟩))
        · exact .inr ⟨msg, caller.state, caller.substate.child, child, hVM, hcallerReads,
            hpm, rfl, a12.symm⟩
      · have hdeep : STACK_DEPTH_LIMIT < evm.message.depth + 1 := by rw [hm]; omega
        have hgas2 : callBaseCost fork
              (decide (toAddressMasked (w v) ∉ evm.substate.accessedAddresses)) +
            routeCost fork (evm.substate.accessedAddresses.insert (toAddressMasked (w v))) route +
            (extendMemory evm.memory.size [(w p, w len), (w off, 32#256)]).cost ≤ evm.gas := by
          rw [hgrowth, hss, hg]; dsimp only; omega
        obtain ⟨after, hcall, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, -⟩ :=
          callStep_deep_of_routes hberlin hst' hcode' hroute' hdeep hgas2
        obtain ⟨after', hcall', hstate⟩ :=
          callStep_deep_state hberlin hst' hcode' hroute' hdeep hgas2
        rw [hcall] at hcall'
        cases hcall'
        rw [hgrowth, memoryExtend_zero] at b10
        refine Safe.of_stepBy (.step (.next hrun (hstep.trans hcall))) (hpost after ?_)
        refine ⟨after.gas, after.state, after.substate, after.returnData, false,
          ⟨⟨b1.trans hc, b2.trans hj, b3.trans hm, by rw [b4, hpc], by rw [b5]; rfl, rfl, rfl,
            b6.trans hrun, b7.trans herr, b8.trans hout, rfl, rfl, rfl⟩, by rw [b10, hsz], hmod,
            ?_⟩, ?_, by simp, by rw [b9, b10]; simp [memoryWrite], .inl ⟨rfl, b9⟩⟩
        · intro f hf
          rcases List.mem_cons.mp hf with rfl | hf
          · exact wordHeld (by rw [b10, hsz]; exact h32)
          · rw [b10]; exact hall f (hfar f hf).1
        · rw [hstate, hs]; exact readsAs_routeState hreads _ _ route
    · exact Safe.of_stepFails hrun hstep (callStep_fails_of_routes hberlin hst' hcode' hroute'
        (by rw [hgrowth, hss, hg]; dsimp only; omega))
  by_cases hpec : .pectra ≤ fork
  · rcases hd : delegatedAddress code with _ | d
    · exact main none (fun _ => hd)
    · rcases hdc : state.getCode (state.getAccount d).codeHash with e | c'
      · exact Safe.of_stepFails hrun hstep (callStep_fails_of_missing hst'
          (by rw [hcodeE]; exact hcodeA) hpec hd (by rw [hs]; exact hdc))
      · exact main (some (d, c')) ⟨hpec, hd, hdc⟩
  · exact main none (fun h => absurd h hpec)

/-- A reached INVALID excludes every successful run. -/
theorem invalid_safe (hlt : pc < code.size) (hb : code[pc] = 0xfe) {e : Evm fork Nat}
    (hk : Known code message pc rest size facts g state sub rd e) : Safe bound runChild Q e := by
  refine Safe.of_hoare (invalid_fe hlt hb) ?_ hk.1
  rintro last ⟨hr, herr⟩
  exact Safe.of_failed ⟨hr, by rw [herr.2.1]; simp⟩

/-- A monotone block proved with extra gas is safe from the actual gas. -/
theorem Safe.of_known {pc' size' extra gas' : Nat} {rest' : List U256}
    {facts' : List (Nat × ByteArray)} {st : TransactionState} {ss : Substate} {rd' : ByteArray}
    {e : Evm fork Nat}
    (hk : Known code message pc rest size facts g state sub rd e)
    (block : HoareGA fork (Known code message pc rest size facts (g + extra) state sub rd)
      (Known code message pc' rest' size' facts' gas' st ss rd'))
    (cont : ∀ gas e', Known code message pc' rest' size' facts' gas st ss rd' e' →
      Safe bound runChild Q e') : Safe bound runChild Q e := by
  obtain ⟨after, reach, ⟨k, ha⟩ | fail⟩ :=
    HoareGA.low block e ⟨extra, Known.addGas hk⟩
  · exact Safe.of_reaches (reach.mono fun h => .step h)
      (cont _ after (Known.of_addGas ha).2)
  · exact Safe.of_reaches (reach.mono fun h => .step h) (Safe.of_failed fail)

/-- A short output cannot turn a cleared word into one: its last byte stays zero. -/
theorem copied_one {memory out : ByteArray} (hz : Holds memory 0 (wordBytes 0))
    (h : loadWord (memoryWrite memory 0 (out.extract 0 (min 32 out.size))) 0 32 = 1) :
    32 ≤ out.size ∧ out.extract 0 32 = word 1 := by
  have hm := hz.1
  rw [size_wordBytes] at hm
  have fit : 0 + (out.extract 0 (min 32 out.size)).size ≤ memory.size := by
    simp only [ByteArray.size_extract]; omega
  have hw := congrArg wordBytes h
  rw [wordBytes_loadWord_eq_bufferBytes, ← memoryReadBytes_eq_bufferBytes
    (by rw [size_memoryWrite fit]; exact hm)] at hw
  by_cases hs : 32 ≤ out.size
  · rw [Nat.min_eq_left hs] at hw fit
    have hh := (holds_memoryWrite fit).2
    rw [show (out.extract 0 32).size = 32 by simp; omega] at hh
    exact ⟨hs, hh.symm.trans hw⟩
  · have last := congrArg (fun bytes => EthLib.Base.byteAtOrZero bytes 31) hw
    have zero := congrArg (fun bytes => EthLib.Base.byteAtOrZero bytes 31) hz.2
    simp only [size_wordBytes, byteAtOrZero_memoryReadBytes hm, Nat.reduceLT, ite_true] at zero
    simp only [byteAtOrZero_memoryReadBytes (by rw [size_memoryWrite fit]; exact hm),
      Nat.reduceLT, ite_true, byteAtOrZero_memoryWrite fit] at last
    rw [ite_eq_right (by simp only [ByteArray.size_extract]; omega), zero] at last
    exact absurd last (by decide)

/-- A monotone prefix reaches a failing instruction even with less gas, or fails earlier. -/
theorem Safe.of_fault_prefix {e : Evm fork Nat} {extra : Nat}
    (hk : Known code message pc rest size facts g state sub rd e)
    (block : HoareGA fork (Known code message pc rest size facts (g + extra) state sub rd)
      (fun high => ∀ k low, high = addGas k low → Safe bound runChild Q low)) :
    Safe bound runChild Q e := by
  obtain ⟨after, reach, ⟨k, ha⟩ | fail⟩ := HoareGA.low block e ⟨extra, Known.addGas hk⟩
  · exact Safe.of_reaches (reach.mono fun h => .step h) (ha k after rfl)
  · exact Safe.of_reaches (reach.mono fun h => .step h) (Safe.of_failed fail)

theorem Safe.of_fault {e : Evm fork Nat}
    (hk : Known code message pc rest size facts g state sub rd e)
    (fault : Spec fork (At code message pc rest e.memory g state sub rd)
      (fun evm => ∃ err, err.aborts = false ∧ Faulted err state sub evm)) :
    Safe bound runChild Q e := by
  refine Safe.of_hoare fault ?_ hk.1
  rintro last ⟨hr, err, -, hf⟩
  exact Safe.of_failed ⟨hr, by rw [hf.2.1]; simp⟩

end BytecodeLogic
