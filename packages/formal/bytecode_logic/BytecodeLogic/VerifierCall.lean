import BytecodeLogic.Call
import BytecodeLogic.Signatures
import BytecodeLogic.Low
import BytecodeLogic.Reads

namespace BytecodeLogic

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (SameOutside ReadsAs)
open GasCosts

variable {fork : Fork}

/-! ## What the code learns from the call -/

/-- A message of the code's STATICCALL to the verifier `verifier` with the call data `data`, from a
state that reads as `start`, ended with no error and the output `out`. -/
def Answered (top : Message fork) (start : TransactionState) (verifier : Nat)
    (data out : ByteArray) : Prop :=
  ∃ (msg : Message fork) (state : TransactionState) (substate : Substate) (child : Evm fork Nat),
    VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg ∧
    ReadsAs state start ∧
    (processMessage fork msg state substate).map Subtype.val = .ok child ∧
    child.error = none ∧ child.output = out

/-- An answer of 32 bytes, as RETURNDATASIZE counts them, whose first 32 bytes are the word of
acceptance, is an `Accepting` verifier. -/
theorem accepting_of_answered {top : Message fork} {start : TransactionState} {verifier : Nat}
    {data out : ByteArray} (h : Answered top start verifier data out)
    (hsize : out.size % 2 ^ 256 = 32) (hword : out.extract 0 32 = resultWord true) :
    Accepting top start verifier data := by
  obtain ⟨msg, state, substate, child, hmsg, hreads, hrun, herr, rfl⟩ := h
  exact ⟨msg, state, substate, child, hmsg, hreads, hrun, herr, hsize, hword⟩

/-- The frame after the STATICCALL: at the next instruction with the flag `ok` pushed, the facts kept and the
32 bytes `X` at 0 known, a state that reads as `start`, and, when `ok`, an answer of the verifier
whose output is the return data, whose first 32 bytes are `X` when it has 32 bytes at least. -/
def VerifierAfter (runtime : ByteArray) (next : Nat) (message : Message fork) (start : TransactionState) (verifier : Nat)
    (data : ByteArray) (rest : List U256) (size : Nat) (facts : List (Nat × ByteArray))
    (evm : Evm fork Nat) : Prop :=
  ∃ (g : Nat) (state : TransactionState) (substate : Substate) (rd X : ByteArray) (ok : Bool),
    Known runtime message next ((if ok then 1 else 0) :: rest) size ((0, X) :: facts) g state
      substate rd evm ∧
    X.size = 32 ∧ ReadsAs state start ∧
    (ok = true → Answered message start verifier data rd ∧ (32 ≤ rd.size → X = rd.extract 0 32))

variable {bound : Nat} {runChild : MessageRunner fork Nat bound}

/-! ## The rule of the call -/

/-- The STATICCALL of ERC7913.verifies, with any gas: from the frame that holds the call's operands, with
the call data `D` in memory at `p + 32` and the facts of memory from 32 on, every run that ends
with no error goes through a frame of `VerifierAfter`. -/
theorem verifierStaticcall {runtime : ByteArray} {pc : Nat} (hlt : pc < runtime.size)
    (hbyte : runtime[pc] = 0xfa) (hfork : .shapella ≤ fork) (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {message : Message fork} {start : TransactionState}
    {v p len size G : Nat} {D : ByteArray} {ask : U256} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} {evm : Evm fork Nat}
    (hsize : size < 2 ^ 80) (hp : p + 32 + len ≤ size) (h32 : 32 ≤ size)
    (hfact : (p + 32, D) ∈ facts) (hD : D.size = len) (hfar : ∀ f ∈ facts, 32 ≤ f.1)
    (hreads : ReadsAs state start)
    (hpost : ∀ evm, VerifierAfter runtime (pc + 1) message start v D rest size facts evm → Safe bound runChild Q evm)
    (hk : Known runtime message pc (ask :: w v :: w (p + 32) :: w len :: 0 :: 32#256 :: rest)
      size facts G state substate rd evm) :
    Safe bound runChild Q evm := by
  have hberlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hfork
  have hbyz : Fork.byzantium ≤ fork := Nat.le_trans (by decide) hfork
  have hparis : Fork.paris ≤ fork := Nat.le_trans (by decide) hfork
  have hdec : Op.ofByte fork (0xfa : UInt8) = some .staticcall := ofByte_of_decode rfl hbyz
  obtain ⟨hat, hsz, hmod, hall⟩ := hk
  obtain ⟨hc, hj, hm, hpc, hst, -, hg, hrun, herr, hout, hs, hss, hrd⟩ := hat
  have hstep : step fork evm = callStep .staticcall evm :=
    step_of_messageInstruction (by rw [hc, hpc]; exact hlt) (by simp only [hc, hpc, hbyte]; exact hdec)
      instruction_staticcall (messageInstruction_staticcall hbyz)
  have hst' : evm.stack.val = ask :: w v :: ((if CallKind.staticcall.sendsValue then [0] else []) ++
      w (p + 32) :: w len :: 0 :: 32#256 :: rest) := hst
  have hpw : (w (p + 32)).toNat = p + 32 := w_toNat (by omega)
  have hlw : (w len).toNat = len := w_toNat (by omega)
  have hext : extendMemory size [(w (p + 32), w len), (0, 32#256)] = ⟨0, 0⟩ :=
    extendMemory_eq_zero _ _ fun q hq => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl
      · exact .inr (ceil32_le (ceil32_mod size) (Nat.le_trans (by rw [hpw, hlw]; omega)
          (le_ceil32 size)))
      · exact .inr (ceil32_le (ceil32_mod size) (Nat.le_trans (by simp; omega) (le_ceil32 size)))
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
    have hgrowth : extendMemory evm.memory.size [(w (p + 32), w len), (0, 32#256)] = ⟨0, 0⟩ := by
      rw [hsz]; exact hext
    by_cases hgas : callBaseCost fork (decide (toAddressMasked (w v) ∉ substate.accessedAddresses)) +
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
        intro child hruns after a1 a2 a3 a4 a5 a6 a8 a9 ao a10 _ a12
        simp only [code_callerFrame, validJumpDestinations_callerFrame, message_callerFrame,
          pc_callerFrame, stack_callerFrame, memory_callerFrame, running_callerFrame,
          error_callerFrame, output_callerFrame, hstack, hgrowth, memoryExtend_zero] at a1 a2 a3 a4 a5 a6 a8 a9 ao
        rw [show BitVec.toNat (0 : U256) = 0 from rfl,
          show BitVec.toNat (32#256) = 32 from rfl] at a6
        generalize hCaller : callerFrame (Meter := Nat) _ _ = caller at hruns
        generalize hMsg : callMessage (Meter := Nat) _ _ _ _ _ caller = msg at hruns
        have hcs : caller.state = (routeState (state.recordAccountRead (toAddressMasked (w v)))
            route).recordAccountRead message.currentTarget := by
          rw [← hCaller, state_callerFrame]; simp [hs, hm]
        have hcallerReads : ReadsAs caller.state start := by
          rw [hcs]; exact readsAs_routeState hreads _ _ route
        rcases hruns with ht | hpm
        · rw [← hMsg] at ht; simp [callMessage] at ht
        have hdataD : memoryReadBytes evm.memory (p + 32) len = D := by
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
        have hfit : 0 + (child.output.extract 0 (min 32 child.output.size)).size ≤
            evm.memory.size := by rw [hsz]; omega
        have hsize' : after.memory.size = size := by
          rw [a6, size_memoryWrite hfit, hsz]
        have h32' : 32 ≤ after.memory.size := by rw [hsize']; exact h32
        apply hpost
        refine ⟨after.gas, after.state, after.substate, after.returnData,
          memoryReadBytes after.memory 0 32, child.error.isNone,
          ⟨⟨a1.trans hc, a2.trans hj, a3.trans hm, by rw [a4, hpc], a5, rfl, rfl, a8.trans hrun,
            a9.trans herr, ao.trans hout, rfl, rfl, rfl⟩, hsize', hmod, ?_⟩,
          size_memoryReadBytes (by omega), by rw [a10]; exact hchild, ?_⟩
        · intro f hf
          rcases List.mem_cons.mp hf with rfl | hf
          · exact holds_low h32'
          · rw [a6]
            exact holdsAll_write_low hW (by rw [hsz]; exact h32) hall hfar f
              (List.mem_cons_of_mem _ hf)
        · intro hok
          refine ⟨⟨msg, caller.state, _, child, hVM, hcallerReads, hpm,
            Option.isNone_iff_eq_none.mp hok, a12.symm⟩, fun h32o => ?_⟩
          rw [a12] at h32o ⊢
          have hmin : min 32 child.output.size = 32 := Nat.min_eq_left h32o
          have hWs : (child.output.extract 0 32).size = 32 := by simp; omega
          have hh := holds_memoryWrite (memory := evm.memory) (start := 0)
            (value := child.output.extract 0 32) (by rw [hWs, hsz]; omega)
          have hh2 := hh.2
          rw [hWs] at hh2
          rw [a6, hmin]
          exact hh2
      · have hdeep : STACK_DEPTH_LIMIT < evm.message.depth + 1 := by rw [hm]; omega
        have hgas2 : callBaseCost fork
              (decide (toAddressMasked (w v) ∉ evm.substate.accessedAddresses)) +
            routeCost fork (evm.substate.accessedAddresses.insert (toAddressMasked (w v))) route +
            (extendMemory evm.memory.size [(w (p + 32), w len), (0, 32#256)]).cost ≤ evm.gas := by
          rw [hgrowth, hss, hg]; dsimp only; omega
        obtain ⟨after, hcall, b1, b2, b3, b4, b5, b6, b7, b8, -, b10, -⟩ :=
          callStep_deep_of_routes hberlin hst' hcode' hroute' hdeep hgas2
        obtain ⟨after', hcall', hstate⟩ := callStep_deep_state hberlin hst' hcode' hroute' hdeep hgas2
        rw [hcall] at hcall'
        cases hcall'
        rw [hgrowth, memoryExtend_zero] at b10
        have h32' : 32 ≤ after.memory.size := by rw [b10, hsz]; exact h32
        refine Safe.of_stepBy (.step (.next hrun (hstep.trans hcall))) (hpost after ?_)
        refine ⟨after.gas, after.state, after.substate, after.returnData,
          memoryReadBytes after.memory 0 32, false,
          ⟨⟨b1.trans hc, b2.trans hj, b3.trans hm, by rw [b4, hpc], by rw [b5]; rfl, rfl, rfl,
            b6.trans hrun, b7.trans herr, b8.trans hout, rfl, rfl, rfl⟩, by rw [b10, hsz], hmod,
            ?_⟩, size_memoryReadBytes (by omega), ?_, by simp⟩
        · intro f hf
          rcases List.mem_cons.mp hf with rfl | hf
          · exact holds_low h32'
          · rw [b10]; exact hall f hf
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

theorem cond_word {M f r : Nat} (hM : M < 2 ^ 256) (hf : f < 2) (hr : r < 2 ^ 256) :
    bitwiseAnd (bitwiseAnd (equal (w r) 32#256)
      (equal (w M) 1036829295478026037710316140930652791116508914853706801996140073055342821376#256))
      (w f) =
    w (if r = 32 ∧ M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 ∧
      f = 1 then 1 else 0) := by
  rw [show (32#256) = w 32 from rfl,
    show (1036829295478026037710316140930652791116508914853706801996140073055342821376#256) =
      w 1036829295478026037710316140930652791116508914853706801996140073055342821376 from rfl,
    equal_w hr (by decide), equal_w hM (by decide)]
  by_cases h1 : r = 32 <;>
    by_cases h2 : M = 1036829295478026037710316140930652791116508914853706801996140073055342821376 <;>
    rcases (by omega : f = 0 ∨ f = 1) with rfl | rfl <;> simp [h1, h2] <;> decide

/-- The selector of `verify`, left-aligned in a word. -/
abbrev SELECTOR_WORD : Nat :=
  1036829295478026037710316140930652791116508914853706801996140073055342821376

theorem resultWord_true_eq_selector : resultWord true = wordBytes (w SELECTOR_WORD) := by
  rw [wordBytes_w (by decide)]
  simp [resultWord, VERIFY_SELECTOR]

end BytecodeLogic
