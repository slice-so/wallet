import CompositeKeyVerifier.Proofs.Low
import BytecodeLogic.Call
import BytecodeLogic.Frames
import BytecodeLogic.Precompile
import CompositeKeyVerifier.Proofs.RecoverBytes

/-!
# The call to ECRECOVER

`staticcall_one_safe`: from the STATICCALL to the precompile at address 1 (at `0x6af`), with the
128 bytes of input at the start of memory, every run that ends with no error ends as one of two
continuations says: with the precompile's 32 bytes of output at `0x40` and as return data, when
it returned some; with no fact of memory and no return data, when it returned none, had too little
gas, or the call was too deep. The states that the call leaves read as the caller's.
`gas_safe` is the GAS before it (at `0x6ae`).
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open GasCosts
open EthLib.Execution.State.TransactionState (SameOutside ReadsAs)
open BytecodeLogic

variable {fork : Fork}

theorem delegatedAddress_empty' : delegatedAddress .empty = none := by
  simp [delegatedAddress, isValidDelegation, DELEGATION_SIZE]

variable {bound : Nat} {runChild : MessageRunner fork Nat bound}

/-- The STATICCALL to ECRECOVER, from any gas. -/
theorem staticcall_one_safe (hfork : .shapella ≤ fork)
    (meets : Meets RunsPrecompile runChild)
    {message : Message fork} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {size : Nat} (hmem : 128 ≤ size) {G : U256} {rest : List U256}
    {g : Nat} {Q : Evm fork Nat → Prop}
    (h32 : (Precompiles.Ecrecover.compute input).size = 32 → ∀ g' state' substate' evm,
      ReadsAs state' state →
      Known CODE message 1712 (1 :: rest) size [(64, Precompiles.Ecrecover.compute input)] g'
        state' substate' (Precompiles.Ecrecover.compute input) evm → Safe bound runChild Q evm)
    (h0 : ∀ (flag : U256) g' state' substate' evm, ReadsAs state' state →
      Known CODE message 1712 (flag :: rest) size [] g' state' substate' .empty evm →
      Safe bound runChild Q evm)
    {evm : Evm fork Nat}
    (h : Known CODE message 1711 (G :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 :: rest) size
      facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  have hberlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hfork
  have hparis : ¬fork < .paris := fun h => absurd (Nat.lt_of_le_of_lt hfork h) (by decide)
  have hlt : 1711 < CODE.size := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  have hbyte : CODE[1711] = 0xfa := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  obtain ⟨hat, hmsize, hmod, hall⟩ := h
  have hext : extendMemory evm.memory.size [((0 : U256), 128#256), (64#256, 32#256)] = ⟨0, 0⟩ := by
    rw [hmsize]
    refine extendMemory_eq_zero _ _ fun q hq => .inr ?_
    have hc := Nat.le_trans hmem (le_ceil32 size)
    simp only [List.mem_cons, List.mem_nil_iff, or_false] at hq
    rcases hq with rfl | rfl
    · exact Nat.le_trans (by decide) hc
    · exact Nat.le_trans (by decide) hc
  have hdata : memoryReadBytes evm.memory 0 128 = input := by
    have := (hall _ hin).2
    simp only at this
    rw [hsize] at this
    exact this
  have hcode : state.getCode (state.getAccount (toAddressMasked 1#256)).codeHash = .ok .empty := by
    show state.getCode (state.getAccount (toAddressMasked 1)).codeHash = _
    rw [hcode1]
    simp [TransactionState.getCode]
  have hdel : Fork.pectra ≤ fork → delegatedAddress .empty = none := fun _ => delegatedAddress_empty'
  have hadded : Precompiles.isPrecompile fork (toAddressMasked 1).toU256.toNat = true := by
    rw [address1_toNat]; exact isPrecompile_one
  have hat' := hat
  obtain ⟨hc, hj, hm, hpc, hst, hmem, hg, hrun, herr, hout, hs, hss, hrd⟩ := hat'
  have hstep : step fork evm = callStep .staticcall evm :=
    step_of_messageInstruction (by rw [hc, hpc]; exact hlt)
      (by simp only [hc, hpc, hbyte]; exact ofByte_of_decode rfl (Nat.le_trans (by decide) hfork))
      instruction_staticcall (messageInstruction_staticcall (Nat.le_trans (by decide) hfork))
  have hst' : evm.stack.val = G :: 1#256 :: ((if CallKind.staticcall.sendsValue then [0] else []) ++
      0 :: 128#256 :: 64#256 :: 32#256 :: rest) := hst
  have hcode' : evm.state.getCode (evm.state.getAccount (toAddressMasked 1#256)).codeHash =
      .ok .empty := by rw [hs]; exact hcode
  have hroute : Routes fork evm.state .empty none := fun _ => delegatedAddress_empty'
  have hreads : ReadsAs ((state.recordAccountRead (toAddressMasked 1#256)).recordAccountRead
      message.currentTarget) state :=
    ((ReadsAs.refl state).recordAccountRead _).recordAccountRead _
  by_cases hlow : g < callBaseCost fork (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses))
  · have hfail := callStep_fails_of_routes (kind := .staticcall) hberlin hst' hcode' hroute
      (by rw [hext, hss, hg]; simp only [routeCost]; omega)
    rcases hfail with ⟨e, he⟩ | ⟨b, hb, hbr, hbe⟩
    · exact Safe.of_step_error hrun (by rw [hstep, he])
    · exact Safe.of_stepBy (.step (.next hrun (by rw [hstep, hb]))) (Safe.of_failed ⟨hbr, hbe⟩)
  have hgas := Nat.le_of_not_lt hlow
  by_cases hdeep : STACK_DEPTH_LIMIT < message.depth + 1
  · obtain ⟨after, hstep', a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13⟩ :=
      callStep_deep_none (kind := .staticcall) hberlin hst' hcode' hroute (by rw [hm]; exact hdeep)
        (by rw [hext, hss, hg]; simpa using hgas)
    refine Safe.of_stepBy (.step (.next hrun (by rw [hstep, hstep'])))
      (h0 0 after.gas after.state after.substate after ?_ ?_)
    · rw [a12, hs, hm]; exact hreads
    · refine ⟨⟨a1.trans hc, a2.trans hj, a3.trans hm, by rw [a4, hpc], a5, rfl, rfl,
        a6.trans hrun, a7.trans herr, a8.trans hout, rfl, rfl, a9⟩, ?_, hmod,
        fun _ hf => by cases hf⟩
      rw [a10, hext, memoryExtend_zero, hmsize]
  have hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT := Nat.le_of_not_lt hdeep
  have hgas' : callBaseCost fork (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses)) +
      (extendMemory evm.memory.size [((0 : U256), 128#256), (64#256, 32#256)]).cost ≤ g := by
    rw [hext]; exact hgas
  by_cases hsub : 3000 ≤ (messageCallGas fork 0 G.toNat g 0
      (callBaseCost fork (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses)))).subCall
  · have hu := callKindPrecompile (kind := .staticcall) (code := CODE) (message := message)
      (pc := 1711) (memory := evm.memory) (gas := g) (state := state) (substate := substate)
      (returnData := rd) (asked := G) (to := 1#256) (inputStart := 0) (inputSize := 128#256)
      (outputStart := 64#256) (outputSize := 32#256) (rest := rest)
      (output := Precompiles.Ecrecover.compute input) (mapped := toAddressMasked 1) hberlin
      (fun _ _ _ h => h) hlt hbyte (ofByte_of_decode rfl (Nat.le_trans (by decide) hfork))
      instruction_staticcall (messageInstruction_staticcall (Nat.le_trans (by decide) hfork)) hcode
      (fun _ => delegatedAddress_empty') hdepth rfl hgas' hpre hadded
    simp only [hext, memoryExtend_zero, address1_toNat, price_one] at hu
    have hdata' : memoryReadBytes evm.memory (BitVec.toNat (0 : U256)) (128#256).toNat = input :=
      hdata
    refine Safe.of_hoareUnder (hu (by rw [hdata']; exact run_one_ok hsub)) meets ?_ hat
    rintro after ⟨caller, msg, sends, hat2⟩
    simp only [incorporateChild_eq, startFrame, startState, hparis, ite_false, Option.isNone_none,
      ite_true, sends.1, routeState] at hat2
    rcases compute_size input with h0' | h32'
    · rw [ByteArray.size_eq_zero_iff.mp h0'] at hat2
      refine h0 1 _ _ _ after hreads (known_of_at' hat2 ?_ hmod fun _ hf => by cases hf)
      rw [size_memoryWrite_of_fit (by simp), hmsize]
    · have hx : (Precompiles.Ecrecover.compute input).extract 0
          (min (32#256).toNat (Precompiles.Ecrecover.compute input).size) =
          Precompiles.Ecrecover.compute input := by
        rw [h32', show (32#256).toNat = 32 from rfl, Nat.min_self, ← h32',
          ByteArray.extract_zero_size]
      rw [hx] at hat2
      have hw : 64 + (Precompiles.Ecrecover.compute input).size ≤ evm.memory.size := by
        rw [h32', hmsize]; omega
      refine h32 h32' _ _ _ after hreads (known_of_at' hat2 ?_ hmod ?_)
      · rw [show (64#256).toNat = 64 from rfl, size_memoryWrite hw, hmsize]
      · exact fun f hf => holdsAll_memoryWrite (facts := []) hw (fun _ h => by cases h) f
          (by simp at hf; simp [hf])
  · have hu := callKindPrecompile_fails (kind := .staticcall) (code := CODE) (message := message)
      (pc := 1711) (memory := evm.memory) (gas := g) (state := state) (substate := substate)
      (returnData := rd) (asked := G) (to := 1#256) (inputStart := 0) (inputSize := 128#256)
      (outputStart := 64#256) (outputSize := 32#256) (rest := rest)
      (mapped := toAddressMasked 1) hberlin
      (fun _ _ _ h => h) hlt hbyte (ofByte_of_decode rfl (Nat.le_trans (by decide) hfork))
      instruction_staticcall (messageInstruction_staticcall (Nat.le_trans (by decide) hfork)) hcode
      (fun _ => delegatedAddress_empty') hdepth rfl hgas' hpre hadded
    simp only [hext, memoryExtend_zero, address1_toNat, price_one] at hu
    refine Safe.of_hoareUnder (hu (.inr (by omega))) meets ?_ hat
    rintro after ⟨caller, msg, sends, hat2⟩
    simp only [incorporateChild_eq, rollbackOnError, exceptionalHalt, startFrame, startState,
      hparis, ite_false, Option.isSome_some, ite_true, Option.isNone_some, sends.1, routeState,
      restoreTxState_self] at hat2
    refine h0 0 _ _ _ after hreads (known_of_at' hat2 ?_ hmod fun _ hf => by cases hf)
    rw [size_memoryWrite_of_fit (by simp), hmsize]


/-- GAS, from any gas: it pushes some word, or the frame stops with an error. -/
theorem gas_safe {message : Message fork} {stack : List U256} {facts : List (Nat × ByteArray)}
    {g : Nat} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {Q : Evm fork Nat → Prop} (hstack : stack.length < STACK_LIMIT)
    {size : Nat} (hnext : ∀ (G : U256) g' evm, Known CODE message 1711 (G :: stack) size facts g'
      state substate rd evm → Safe bound runChild Q evm)
    {evm : Evm fork Nat} (h : Known CODE message 1710 stack size facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  have hlt : 1710 < CODE.size := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  have hbyte : CODE[1710] = 0x5a := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  by_cases hg : 2 ≤ g
  · exact Safe.of_hoare (Known.of_at fun _ => gas_rule hlt hbyte hg hstack)
      (fun e he => hnext _ _ e he) h
  · refine Safe.of_hoare (gas_short (op := .gas) hlt hbyte (ofByte_of_decode rfl
      (Fork.frontier_le _)) (by evm_halts_frame) (by simp only [Op.constantGas, OPCODE_GAS, BASE]; omega))
      (fun e he => ?_) h.1
    obtain ⟨hr, x, -, hf⟩ := he
    exact Safe.of_failed ⟨hr, by rw [hf.2.1]; simp⟩

end CompositeKeyVerifier.Recover
