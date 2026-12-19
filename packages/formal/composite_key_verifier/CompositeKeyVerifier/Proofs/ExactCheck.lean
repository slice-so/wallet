import CompositeKeyVerifier.Proofs.RecoverExact
import BytecodeLogic.Precompile

/-!
# The check of a 20-byte member, with enough gas, naming its message

`address_on`: `address_exact` (`Proofs/RecoverExact.lean`) as a `HoareOn` triple whose runner may
fail only on the message to ECRECOVER (`ToPrecompile`). The blocks are those of `address_exact`;
only the call differs, by `callKindPrecompile_on`.
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open CompositeKeyVerifier.Recover (CallEnd AddressEnd AddressEnd.lift ADDRESS_COST
  delegatedAddress_empty' recoverOut wordBytes_beAt after_call_eq after_call_ne after_call_empty
  callRest to_call64 to_call65 join64 join65 gas_step length_callStack input64 input65 recovered_64
  recovered_65 recovered_other other_refuses size_slice)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- `staticcall_one_exact`, with the runner failing only on the message to ECRECOVER. -/
theorem staticcall_one_on (hfork : .shapella ≤ fork) {state : TransactionState}
    {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {size : Nat} (hmem : 128 ≤ size) {rest : List U256} {g : Nat}
    (hg : 6048 ≤ g) (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 1711 (w g :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 :: rest) size
        facts g state substate rd)
      (CallEnd (message := message) state substate input rest size g) := by
  intro bound runChild meets evm h within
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
  have hadded : Precompiles.isPrecompile fork (toAddressMasked 1).toU256.toNat = true := by
    rw [address1_toNat]; exact isPrecompile_one
  have hreads : ReadsAs ((state.recordAccountRead (toAddressMasked 1#256)).recordAccountRead
      message.currentTarget) state :=
    ((ReadsAs.refl state).recordAccountRead _).recordAccountRead _
  have hcb := BytecodeLogic.callBaseCost_le hberlin
    (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses))
  have hgas' : callBaseCost fork (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses)) +
      (extendMemory evm.memory.size [((0 : U256), 128#256), (64#256, 32#256)]).cost ≤ g := by
    rw [hext]; dsimp only; omega
  have hsub' := subCall_all (fork := fork) hberlin (show callBaseCost fork
    (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses)) ≤ g by omega)
  have hG : (w g).toNat = g := w_toNat hgw
  have hu := callKindPrecompile_on (kind := .staticcall) (code := CODE) (message := message)
    (pc := 1711) (memory := evm.memory) (gas := g) (state := state) (substate := substate)
    (returnData := rd) (asked := w g) (to := 1#256) (inputStart := 0) (inputSize := 128#256)
    (outputStart := 64#256) (outputSize := 32#256) (rest := rest)
    (output := Precompiles.Ecrecover.compute input) (mapped := toAddressMasked 1) hberlin
    hlt hbyte (ofByte_of_decode rfl (Nat.le_trans (by decide) hfork))
    instruction_staticcall (messageInstruction_staticcall (Nat.le_trans (by decide) hfork)) hcode
    (fun _ => delegatedAddress_empty') hdepth hgas' hpre hadded
  simp only [hext, memoryExtend_zero, address1_toNat, price_one, hG] at hu
  rw [hsub'] at hu
  have hdata' : memoryReadBytes evm.memory (BitVec.toNat (0 : U256)) (128#256).toNat = input :=
    hdata
  have hrun := run_one_ok (fork := fork) (data := input) (n := maxMessageCallGas (g -
    callBaseCost fork (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses))))
    (by simp only [maxMessageCallGas]; omega)
  obtain ⟨after, hreach, hq⟩ := hu (by rw [hdata']; exact hrun) bound runChild meets evm hat
    within
  refine ⟨after, hreach, hq.imp (fun hq => ?_) id⟩
  obtain ⟨caller, msg, sends, hat2⟩ := hq
  simp only [incorporateChild_eq, startFrame, startState, hparis, ite_false, Option.isNone_none,
    ite_true, sends.1, routeState] at hat2
  have hgeq : g - ((messageCallGas fork 0 g g 0
      (callBaseCost fork (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses)))).cost + 0) +
      (maxMessageCallGas (g - callBaseCost fork
        (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses))) - 3000) =
      g - (callBaseCost fork (decide (toAddressMasked 1 ∉ substate.accessedAddresses)) + 3000) := by
    rw [cost_call, hsub']
    show _ = g - (callBaseCost fork (decide (toAddressMasked 1#256 ∉ substate.accessedAddresses)) +
      3000)
    simp only [maxMessageCallGas]
    omega
  rw [hgeq] at hat2
  rcases compute_size input with h0' | h32'
  · rw [ByteArray.size_eq_zero_iff.mp h0'] at hat2
    refine ⟨_, _, hreads, .inr ⟨h0', known_of_at' hat2 ?_ hmod fun _ hf => by cases hf⟩⟩
    rw [size_memoryWrite_of_fit (by simp), hmsize]
  · have hx : (Precompiles.Ecrecover.compute input).extract 0
        (min (32#256).toNat (Precompiles.Ecrecover.compute input).size) =
        Precompiles.Ecrecover.compute input := by
      rw [h32', show (32#256).toNat = 32 from rfl, Nat.min_self, ← h32',
        ByteArray.extract_zero_size]
    rw [hx] at hat2
    have hw : 64 + (Precompiles.Ecrecover.compute input).size ≤ evm.memory.size := by
      rw [h32', hmsize]; omega
    refine ⟨_, _, hreads, .inl ⟨h32', known_of_at' hat2 ?_ hmod ?_⟩⟩
    · rw [show (64#256).toNat = 64 from rfl, size_memoryWrite hw, hmsize]
    · exact fun f hf => holdsAll_memoryWrite (facts := []) hw (fun _ h => by cases h) f
        (by simp at hf; simp [hf])

/-- `call_exact`, with the runner failing only on the message to ECRECOVER. -/
theorem call_on (hfork : .shapella ≤ fork) {state : TransactionState} {substate : Substate}
    {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N A i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hAb : A < 2 ^ 160) (hA0 : A ≠ 0)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {p size : Nat} (hp : 96 ≤ p) (hp' : p < 2 ^ 254)
    (hmem : 128 ≤ size) {g : Nat} (hg : 6300 + growth size (p + 32) ≤ g) (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 1711 (w g :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 ::
        callRest N A i s a m dg c t sigLen sd hash keyLen p) size facts g state substate rd)
      (AddressEnd (message := message) state (recoverOut input) A g 6230
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 22) dg c t sigLen sd hash keyLen) size p) := by
  refine HoareOn.seq (staticcall_one_on hfork hpre hcode1 hdepth hin hsize hmem
    (by omega) hgw) (HoareOn.of_hoare ?_)
  have hberlin : Fork.berlin ≤ fork := Nat.le_trans (by decide) hfork
  have hcb := BytecodeLogic.callBaseCost_le hberlin
    (decide (toAddressMasked 1 ∉ substate.accessedAddresses))
  obtain ⟨cb, hcbe⟩ : ∃ cb, callBaseCost fork
      (decide (toAddressMasked 1 ∉ substate.accessedAddresses)) = cb := ⟨_, rfl⟩
  rw [hcbe] at hcb
  rintro evm ⟨st, sub, hreads, ⟨h32, hk⟩ | ⟨h0, hk⟩⟩ <;> simp only [hcbe] at hk
  · have hout : recoverOut input = beAt (Precompiles.Ecrecover.compute input) 0 32 := by
      simp [recoverOut, h32]
    have hk' : Known CODE message 1712 (1 :: callRest N A i s a m dg c t sigLen sd hash keyLen p)
        size [(64, wordBytes (w (beAt (Precompiles.Ecrecover.compute input) 0 32)))]
        (g - (cb + 3000)) st sub (Precompiles.Ecrecover.compute input) evm := by
      rw [wordBytes_beAt h32]; exact hk
    rw [hout]
    by_cases heq : beAt (Precompiles.Ecrecover.compute input) 0 32 % 2 ^ 160 = A
    · obtain ⟨e, hr, he⟩ := (after_call_eq hfork hb h32 heq hmem
        (gas := g - (cb + 3000)) (by omega)).toG.toHoare evm hk'
      exact ⟨e, hr, .inl ⟨heq, _, st, sub, _, by omega, by omega, hreads, he⟩⟩
    · obtain ⟨e, hr, he⟩ := (after_call_ne hfork hb h32 hAb heq hmem hp hp'
        (gas := g - (cb + 3000)) (by omega)).toG.toHoare evm hk'
      exact ⟨e, hr, .inr ⟨heq, st, sub, hreads, he⟩⟩
  · have hout : recoverOut input = 0 := by simp [recoverOut, h0]
    rw [hout]
    obtain ⟨e, hr, he⟩ := (after_call_empty hfork hb hAb hA0 hmem hp hp'
      (gas := g - (cb + 3000)) (by omega)).toG.toHoare evm hk
    exact ⟨e, hr, .inr ⟨fun h => hA0 (by simpa using h.symm), st, sub, hreads, he⟩⟩

/-- `address_exact`, with the runner failing only on the message to ECRECOVER. -/
theorem address_on (hfork : .shapella ≤ fork) {state : TransactionState} {substate : Substate}
    {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N A i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hA : beAt message.data (m + 134) 20 = A)
    (hA0 : A ≠ 0) (hN : N < 2 ^ 16) (hfit : a + 3 + sd + N ≤ message.data.size)
    {p size : Nat} (hp : 96 ≤ p) (hp' : p < 2 ^ 254) (hmem : 128 ≤ size) {gas : Nat}
    (hg : ADDRESS_COST + growth size (p + 32) ≤ gas) (hgw : gas < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 1307 (verifiesStack N 20 i s a m dg c t sigLen sd hash keyLen) size
        [(64, wordBytes (w p))] gas state substate rd)
      (AddressEnd (message := message) state
        (recovered dg (slice message.data (a + 3 + sd) (a + 3 + sd + N))) A gas ADDRESS_COST
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 22) dg c t sigLen sd hash keyLen) size p) := by
  have hAb : A < 2 ^ 160 := hA ▸ Recover.beAt20_lt message.data (m + 134)
  have hdg := hb.digest
  unfold ADDRESS_COST at hg ⊢
  by_cases h64 : N = 64
  · subst h64
    refine HoareOn.seq (HoareOn.of_hoare (Triple.seq (to_call64 hfork hb hA hmem
      (gas := gas) (by omega)).toG.toHoare (Triple.seq (gas_step length_callStack (by omega))
        (Triple.of_imp fun _ h => join64 hdg h)))) (HoareOn.consequence (call_on hfork hpre
          hcode1 hdepth hb hAb hA0 (List.mem_cons_self ..) (by simp [input64, size_word]) hp hp'
          hmem (g := gas - 277 - 2) (by omega) (by omega)) (fun _ h => h) fun e h => ?_)
    exact AddressEnd.lift (d := 279) (recovered_64 hfit).symm (by omega) (by omega) (by omega) h
  by_cases h65 : N = 65
  · subst h65
    refine HoareOn.seq (HoareOn.of_hoare (Triple.seq (to_call65 hfork hb hA hmem
      (gas := gas) (by omega)).toG.toHoare (Triple.seq (gas_step length_callStack (by omega))
        (Triple.of_imp fun _ h => join65 hdg h)))) (HoareOn.consequence (call_on hfork hpre
          hcode1 hdepth hb hAb hA0 (List.mem_cons_self ..) (by simp [input65, size_word]) hp hp'
          hmem (g := gas - 263 - 2) (by omega) (by omega)) (fun _ h => h) fun e h => ?_)
    exact AddressEnd.lift (d := 265) (recovered_65 hfit).symm (by omega) (by omega) (by omega) h
  have hsz : (slice message.data (a + 3 + sd) (a + 3 + sd + N)).size = N := by
    rw [size_slice hfit]; omega
  refine HoareOn.of_hoare (Triple.consequence (other_refuses hfork hb hA hA0 hN h64 h65 hp hp'
    (gas := gas) (by omega)).toG.toHoare (fun _ h => h) fun e he => .inr ⟨?_, state, substate,
      ReadsAs.refl state, he⟩)
  rw [recovered_other (by omega) (by omega)]
  exact fun h => hA0 (by simpa using h.symm)

end CompositeKeyVerifier.Exact
