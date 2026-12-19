import CompositeKeyVerifier.Proofs.ExactLongRunner
import CompositeKeyVerifier.Proofs.VerifierBlock
import BytecodeLogic.Call

/-!
# The STATICCALL to a verifier that settles, with enough gas

`staticcall_verifier_on`: the STATICCALL of `ERC7913.verifies` (`0x6f9`), asking for all the frame's
gas, to a verifier that settles on the call data (`VerifierSettles`), with room for one more frame
and enough gas that the message gets what the verifier needs. As a `HoareOn` triple whose runner may
fail only on that message (`ToVerifier`), the call goes on at `0x6fa` (`CallDone`): with the flag of
the frame that ends the message, its output as return data and its first 32 bytes at 0, a state that
reads as `start`, and the gas left bounded on both sides. The flag, the size of the output and its
first word give the word of acceptance exactly when the verifier is `Accepting` the call data.
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork}

/-- The frame after the STATICCALL to the verifier `v` with the call data `D`, from a frame with `G`
gas: at `0x6fa` with the flag of the frame `child` that ended the message pushed, its output as
return data and its first 32 bytes `X` at 0, the facts kept and a state that reads as `start`. The
gas left is at most `G`, at least one 64th of what is left after the access, and, when `child` has
no error, at least `G` less the access and `need`. The flag, the size of the output and its first
32 bytes give the word of acceptance exactly when `v` is `Accepting` `D`. -/
def CallDone (message : Message fork) (start : TransactionState) (v : Nat) (D : ByteArray)
    (rest : List U256) (size : Nat) (facts : List (Nat × ByteArray)) (G need : Nat)
    (evm : Evm fork Nat) : Prop :=
  ∃ (st : TransactionState) (sub : Substate) (child : Evm fork Nat) (g : Nat) (X : ByteArray),
    Known CODE message 1786 ((if child.error.isNone then 1 else 0) :: rest) size ((0, X) :: facts)
      g st sub child.output evm ∧
    X.size = 32 ∧ (32 ≤ child.output.size → X = child.output.extract 0 32) ∧ ReadsAs st start ∧
    g ≤ G ∧ (G - 6000) / 64 ≤ g ∧ (child.error = none → G ≤ g + 6000 + need) ∧
    ((child.error = none ∧ child.output.size % 2 ^ 256 = 32 ∧
      child.output.extract 0 32 = resultWord true) ↔ Accepting message start v D)

/-- The STATICCALL at `0x6f9`, asking for all `G` gas of the frame, to a verifier that settles on
the call data `D` with `need` gas, with room for one more frame, `D` in memory at `p + 32` and the
facts of memory from 32 on, and enough gas that the message gets `need`: the runner may fail only on
the message to the verifier, and otherwise the call goes on to `CallDone`. -/
theorem staticcall_verifier_on (hfork : .shapella ≤ fork) {message : Message fork}
    {start : TransactionState} {v need : Nat} {D : ByteArray}
    (hsettle : VerifierSettles message start v D need)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {p len size G : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray}
    (hsize : size < 2 ^ 64) (hp : p + 32 + len ≤ size) (h32 : 32 ≤ size)
    (hfact : (p + 32, D) ∈ facts) (hD : D.size = len) (hfar : ∀ f ∈ facts, 32 ≤ f.1)
    (hreads : ReadsAs state start) (hgw : G < 2 ^ 256) (hg : 6000 ≤ G)
    (hneed : need ≤ (G - 6000) - (G - 6000) / 64)
    (hstack : rest.length + 7 < STACK_LIMIT) :
    HoareOn fork Runs (ToVerifier message start need)
      (Known CODE message 1785 (w G :: w v :: w (p + 32) :: w len :: 0 :: 32#256 :: rest)
        size facts G state substate rd)
      (CallDone message start v D rest size facts G need) := by
  have hberlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hfork
  have hbyz : Fork.byzantium ≤ fork := Nat.le_trans (by decide) hfork
  have hparis : Fork.paris ≤ fork := Nat.le_trans (by decide) hfork
  have hlt : 1785 < CODE.size := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  have hbyte : CODE[1785] = 0xfa := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  have hdec : Op.ofByte fork (0xfa : UInt8) = some .staticcall := ofByte_of_decode rfl hbyz
  obtain ⟨⟨code, route, hcode0, hroute0⟩, hans⟩ := hsettle
  -- The code of the verifier and its route, at the state of the call.
  have hgc : ∀ x, state.getCode (state.getAccount x).codeHash =
      start.getCode (start.getAccount x).codeHash := fun x => by
    rw [hreads.1.getAccount_eq List.not_mem_nil, hreads.2]
  have hcodeA : state.getCode (state.getAccount (toAddressMasked (w v))).codeHash = .ok code :=
    (hgc _).trans hcode0
  have hroute : Routes fork state code route := hroute0.congr hgc
  have hpw : (w (p + 32)).toNat = p + 32 := w_toNat (by omega)
  have hlw : (w len).toNat = len := w_toNat (by omega)
  have hext : extendMemory size [(w (p + 32), w len), (0, 32#256)] = ⟨0, 0⟩ :=
    extendMemory_eq_zero _ _ fun q hq => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl
      · exact .inr (ceil32_le (ceil32_mod size) (Nat.le_trans (by rw [hpw, hlw]; omega)
          (le_ceil32 size)))
      · exact .inr (ceil32_le (ceil32_mod size) (Nat.le_trans (by simp; omega) (le_ceil32 size)))
  -- The access and the route cost at most 6000; the message gets all but a 64th of the rest.
  have hcb := BytecodeLogic.callBaseCost_le hberlin
    (decide (toAddressMasked (w v) ∉ substate.accessedAddresses))
  have hrc := routeCost_le hberlin (substate.accessedAddresses.insert (toAddressMasked (w v))) route
  obtain ⟨cb, hcbe⟩ : ∃ cb, callBaseCost fork
      (decide (toAddressMasked (w v) ∉ substate.accessedAddresses)) = cb := ⟨_, rfl⟩
  obtain ⟨rc, hrce⟩ : ∃ rc, routeCost fork
      (substate.accessedAddresses.insert (toAddressMasked (w v))) route = rc := ⟨_, rfl⟩
  rw [hcbe] at hcb
  rw [hrce] at hrc
  have hsub := subCall_all (fork := fork) (g := G) (cb := cb + rc) hberlin (by omega)
  have hG : (w G).toNat = G := w_toNat hgw
  refine HoareOn.of_child fun evm hk => ?_
  obtain ⟨hat, hsz, hmod, hall⟩ := hk
  obtain ⟨hc, hj, hm, hpc, hst, -, hg', hrun, herr, hout, hs, hss, hrd⟩ := hat
  have hstep : step fork evm = callStep .staticcall evm :=
    step_of_messageInstruction (by rw [hc, hpc]; exact hlt)
      (by simp only [hc, hpc, hbyte]; exact hdec)
      instruction_staticcall (messageInstruction_staticcall hbyz)
  have hst' : evm.stack.val = w G :: w v :: ((if CallKind.staticcall.sendsValue then [0] else []) ++
      w (p + 32) :: w len :: 0 :: 32#256 :: rest) := hst
  have hcode' : evm.state.getCode (evm.state.getAccount (toAddressMasked (w v))).codeHash =
      .ok code := by rw [hs]; exact hcodeA
  have hroute' : Routes fork evm.state code route := by rw [hs]; exact hroute
  have hgrowth : extendMemory evm.memory.size [(w (p + 32), w len), (0, 32#256)] = ⟨0, 0⟩ := by
    rw [hsz]; exact hext
  obtain ⟨stk, hstk, hcall⟩ := callStep_child_of_routes hberlin hst' hcode' hroute'
    (by rw [hm]; exact hdepth) (by rw [hgrowth, hss, hg', hcbe, hrce]; dsimp only; omega)
  rw [← hstep] at hcall
  dsimp only at hcall
  simp only [hgrowth, hss, hg', hcbe, hrce, hG, hsub] at hcall
  generalize hCaller : callerFrame (Meter := Nat) _ _ = caller at hcall
  generalize hMsg : callMessage (Meter := Nat) _ _ _ _ _ caller = msg at hcall
  -- The caller and the message.
  have hcs : caller.state = (routeState (state.recordAccountRead (toAddressMasked (w v)))
      route).recordAccountRead message.currentTarget := by
    rw [← hCaller, state_callerFrame]; simp [hs, hm]
  have hcallerReads : ReadsAs caller.state start := by
    rw [hcs]; exact readsAs_routeState hreads _ _ route
  have hcgas : caller.gas = G - (maxMessageCallGas (G - (cb + rc)) + (cb + rc)) := by
    have hc := BytecodeLogic.cost_call (fork := fork) (g := G) (G := G) (cb := cb + rc)
    rw [hsub] at hc
    rw [← hCaller]; simp [gas_callerFrame, GasMeter.drain]
    exact congrArg (fun x => G - x) hc
  have hmgas : msg.gas = maxMessageCallGas (G - (cb + rc)) := by
    rw [← hMsg]; simp [callMessage]
  have hdataD : memoryReadBytes evm.memory (p + 32) len = D := by
    have := (hall _ hfact).2; rwa [hD] at this
  have hVM : VerifierMessage message caller.state (toAddressMasked (BitVec.ofNat 256 v)) D msg := by
    refine ⟨code, route, ?_, hroute.congr fun x => by rw [hcs, getCode_routeState], ?_⟩
    · rw [hcs, getCode_routeState]; exact hcodeA
    · rw [← hMsg, ← hCaller]
      simp [callMessage, hm, hpw, hlw, memoryExtend_zero, hdataD]
  have hneed' : need ≤ msg.gas := by
    rw [hmgas]; simp only [maxMessageCallGas]; omega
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
  refine ⟨hrun, caller, msg, _, hcall, ⟨v, D, ⟨⟨code, route, hcode0, hroute0⟩, hans⟩, hVM,
    hcallerReads, hneed'⟩, fun child hcg hruns => .inl ?_⟩
  have hlen : caller.stack.val.length < STACK_LIMIT := by
    rw [← hCaller]; simp only [stack_callerFrame, hstk]; omega
  obtain ⟨after, hres, a1, a2, a3, a4, a5, a6, a7, a8, a9, ao, a10, a11, a12⟩ :=
    resumeCall_eq (child := child) (o := 0) (osz := 32#256) hlen
  refine ⟨after, hres, ?_⟩
  -- The frame that ends the message is the one that `VerifierSettles` gives.
  rcases hruns with ht | hpm
  · rw [← hMsg] at ht; simp [callMessage] at ht
  obtain ⟨child', hpm', hgasc, hiff⟩ := hans msg caller.state caller.substate.child hVM hcallerReads hneed'
  rw [hpm] at hpm'
  cases hpm'
  obtain ⟨ended, hdo, hended⟩ := EthLib.Base.map_ok_iff.mp hpm
  have hchild : ReadsAs child.state start := by
    rw [← hended]
    exact (processMessage_readsAs_static hparis hstatic hdo).trans hcallerReads
  have hcm : caller.memory = evm.memory := by
    rw [← hCaller]; simp [memory_callerFrame, memoryExtend_zero]
  simp only [← hCaller, code_callerFrame, validJumpDestinations_callerFrame, message_callerFrame,
    pc_callerFrame, stack_callerFrame, running_callerFrame, error_callerFrame,
    output_callerFrame, hstk] at a1 a2 a3 a4 a5 a8 a9 ao
  rw [hcm, show BitVec.toNat (0 : U256) = 0 from rfl,
    show BitVec.toNat (32#256) = 32 from rfl] at a6
  have hW : (child.output.extract 0 (min 32 child.output.size)).size ≤ 32 := by simp; omega
  have hfit : 0 + (child.output.extract 0 (min 32 child.output.size)).size ≤
      evm.memory.size := by rw [hsz]; omega
  have hsize' : after.memory.size = size := by rw [a6, size_memoryWrite hfit, hsz]
  have h32' : 32 ≤ after.memory.size := by rw [hsize']; exact h32
  refine ⟨after.state, after.substate, child, after.gas, memoryReadBytes after.memory 0 32,
    ⟨⟨a1.trans hc, a2.trans hj, a3.trans hm, by rw [a4, hpc], a5, rfl, rfl, a8.trans hrun,
      a9.trans herr, ao.trans hout, rfl, rfl, a12⟩, hsize', hmod, ?_⟩,
    size_memoryReadBytes (by omega), ?_, by rw [a10, state_incorporateChild]; exact hchild,
    ?_, ?_, ?_, hiff⟩
  · intro f hf
    rcases List.mem_cons.mp hf with rfl | hf
    · exact holds_low h32'
    · rw [a6]
      exact holdsAll_write_low hW (by rw [hsz]; exact h32) hall hfar f
        (List.mem_cons_of_mem _ hf)
  · intro h32o
    have hmin : min 32 child.output.size = 32 := Nat.min_eq_left h32o
    have hWs : (child.output.extract 0 32).size = 32 := by simp; omega
    have hh := holds_memoryWrite (memory := evm.memory) (start := 0)
      (value := child.output.extract 0 32) (by rw [hWs, hsz]; omega)
    have hh2 := hh.2
    rw [hWs] at hh2
    rw [a6, hmin]
    exact hh2
  · rw [a7, hcgas]
    have : maxMessageCallGas (G - (cb + rc)) ≤ G - (cb + rc) := Nat.sub_le _ _
    have hcg' : child.gas ≤ msg.gas := hcg
    rw [hmgas] at hcg'
    omega
  · rw [a7, hcgas]
    simp only [maxMessageCallGas]
    omega
  · intro hnone
    have := hgasc hnone
    rw [a7, hcgas]
    rw [hmgas] at this
    simp only [maxMessageCallGas] at this ⊢
    omega

end CompositeKeyVerifier.Exact
