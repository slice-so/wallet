import CompositeKeyVerifier.Proofs.Recover
import BytecodeLogic.Call

/-!
# The check of a 20-byte member, with enough gas

`address_exact`: from `_verifies` (`0x51b`) for a nonzero 20-byte member `A`, with
`ADDRESS_COST` gas beyond the growth of memory for the word of refusal, room for one more frame,
and the precompile ECRECOVER at address 1 (`RunsPrecompile`), the check decides exactly
(`AddressEnd`): when `recovered dg entry % 2 ^ 160 = A`, the run reaches the head of the loop at
the next member, with one more member signed, the same memory and free memory pointer, and at
most `ADDRESS_COST` gas spent; otherwise `verify` returns the word of refusal. A signature of
another length than 64 or 65 bytes, or one from which ECRECOVER returns nothing, recovers 0, which
is no member. The states that the run leaves read as the one it starts from, so the account at
address 1 still holds no code there (`codeHash_of_readsAs`). The cost covers a cold or a warm
address 1: nothing is assumed of the substate.
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork}

variable {message : Message fork}

/-- Where the STATICCALL to ECRECOVER on `input` ends, with enough gas: at `0x6b0`, the call having
succeeded, with the output at `0x40` and as return data when it has 32 bytes, with no fact of
memory and no return data when it has none; the gas less the access to address 1 and the price
of ECRECOVER. -/
def CallEnd (state : TransactionState) (substate : Substate) (input : ByteArray) (rest : List U256)
    (size g : Nat) (evm : Evm fork Nat) : Prop :=
  ∃ st sub, ReadsAs st state ∧
    let g' := g - (callBaseCost fork (decide (toAddressMasked 1 ∉ substate.accessedAddresses)) +
      3000)
    ((Precompiles.Ecrecover.compute input).size = 32 ∧
        Known CODE message 1712 (1 :: rest) size [(64, Precompiles.Ecrecover.compute input)] g' st
          sub (Precompiles.Ecrecover.compute input) evm) ∨
      ((Precompiles.Ecrecover.compute input).size = 0 ∧
        Known CODE message 1712 (1 :: rest) size [] g' st sub .empty evm)

/-- The STATICCALL to ECRECOVER, with all the frame's gas asked, at least 6048, and room for one
more frame. -/
theorem staticcall_one_exact (hfork : .shapella ≤ fork) {state : TransactionState}
    {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {size : Nat} (hmem : 128 ≤ size) {rest : List U256} {g : Nat}
    (hg : 6048 ≤ g) (hgw : g < 2 ^ 256) :
    HoareUnder fork RunsPrecompile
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
  have hu := callKindPrecompile (kind := .staticcall) (code := CODE) (message := message)
    (pc := 1711) (memory := evm.memory) (gas := g) (state := state) (substate := substate)
    (returnData := rd) (asked := w g) (to := 1#256) (inputStart := 0) (inputSize := 128#256)
    (outputStart := 64#256) (outputSize := 32#256) (rest := rest)
    (output := Precompiles.Ecrecover.compute input) (mapped := toAddressMasked 1) hberlin
    (fun _ _ _ h => h) hlt hbyte (ofByte_of_decode rfl (Nat.le_trans (by decide) hfork))
    instruction_staticcall (messageInstruction_staticcall (Nat.le_trans (by decide) hfork)) hcode
    (fun _ => delegatedAddress_empty') hdepth rfl hgas' hpre hadded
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

/-- How the check of a 20-byte member `A` ends, for the recovered word `R`, from a frame with
`gas`: at the frame `next` at the head of the loop with at most `cost` gas less, memory of `size`
bytes and the free memory pointer `p`, when the low 160 bits of `R` are `A`; with the word of
refusal returned otherwise. The states read as `state`. -/
def AddressEnd (state : TransactionState) (R A gas cost : Nat) (next : List U256) (size p : Nat)
    (evm : Evm fork Nat) : Prop :=
  (R % 2 ^ 160 = A ∧ ∃ g st sub rd', g ≤ gas ∧ gas ≤ g + cost ∧ ReadsAs st state ∧
      Known CODE message 688 next size [(64, wordBytes (w p))] g st sub rd' evm) ∨
    (R % 2 ^ 160 ≠ A ∧ ∃ st sub, ReadsAs st state ∧ Returned st sub false evm)

/-- An end from a frame with `d` gas less is an end with `d` more spent. -/
theorem AddressEnd.lift {state : TransactionState} {R R' A gas gas' cost cost' d : Nat}
    {next : List U256} {size p : Nat} {evm : Evm fork Nat} (hR : R = R') (hg : gas ≤ gas' + d)
    (hg' : gas' ≤ gas) (hc : cost + d ≤ cost')
    (h : AddressEnd (message := message) state R A gas' cost next size p evm) :
    AddressEnd (message := message) state R' A gas cost' next size p evm := by
  subst hR
  exact h.imp (fun ⟨hr, g, st, sub, rd', h1, h2, hk⟩ =>
    ⟨hr, g, st, sub, rd', by omega, by omega, hk⟩) id

/-- From the call to ECRECOVER on `input` (`0x6af`), with all the frame's gas asked, enough of
it and room for one more frame, to the end of the check. -/
theorem call_exact (hfork : .shapella ≤ fork) {state : TransactionState} {substate : Substate}
    {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N A i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hAb : A < 2 ^ 160) (hA0 : A ≠ 0)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {p size : Nat} (hp : 96 ≤ p) (hp' : p < 2 ^ 254)
    (hmem : 128 ≤ size) {g : Nat} (hg : 6300 + growth size (p + 32) ≤ g) (hgw : g < 2 ^ 256) :
    HoareUnder fork RunsPrecompile
      (Known CODE message 1711 (w g :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 ::
        callRest N A i s a m dg c t sigLen sd hash keyLen p) size facts g state substate rd)
      (AddressEnd (message := message) state (recoverOut input) A g 6230
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 22) dg c t sigLen sd hash keyLen) size p) := by
  refine HoareUnder.seq (staticcall_one_exact hfork hpre hcode1 hdepth hin hsize hmem
    (by omega) hgw) (HoareUnder.of_hoare ?_)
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

/-- The gas that the check of a 20-byte member needs, beyond the growth of memory for the word of
refusal, and the most it spends when the member signs. To the call: at most 277 gas of steps and
2 of GAS. The call: at most 3000 for the access to address 1 (2600 cold before Glamsterdam, 3000
from it; 100 warm), and 3000 for ECRECOVER, which needs 3048 gas left after the access for all but
one 64th of it to cover the 3000. After it: 300 gas of steps, of which the next member's frame is
reached with 230 spent. So 279 + 3000 + 3000 + 300 = 6579 gas suffice, and 6509 at most are spent. -/
def ADDRESS_COST : Nat := 6600

/-- GAS at `0x6ae`, read with the gas left. -/
theorem gas_step {stack : List U256} {size : Nat} {facts : List (Nat × ByteArray)} {g : Nat}
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hstack : stack.length < STACK_LIMIT) (hg : 2 ≤ g) :
    Hoare fork (Known CODE message 1710 stack size facts g state substate rd)
      (Known CODE message 1711 (w (g - 2) :: stack) size facts (g - 2) state substate rd) :=
  Known.of_at fun _ => gas_rule (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hg hstack

/-- The check of a 20-byte member `A` against the entry of `N` bytes at `a + 3 + sd` of the call
data, with enough gas and room for one more frame: the member signs, and the loop goes on to the
next member, exactly when `recovered` of the entry's signature gives `A`; otherwise `verify`
refuses. -/
theorem address_exact (hfork : .shapella ≤ fork) {state : TransactionState} {substate : Substate}
    {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N A i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hA : beAt message.data (m + 134) 20 = A)
    (hA0 : A ≠ 0) (hN : N < 2 ^ 16) (hfit : a + 3 + sd + N ≤ message.data.size)
    {p size : Nat} (hp : 96 ≤ p) (hp' : p < 2 ^ 254) (hmem : 128 ≤ size) {gas : Nat}
    (hg : ADDRESS_COST + growth size (p + 32) ≤ gas) (hgw : gas < 2 ^ 256) :
    HoareUnder fork RunsPrecompile
      (Known CODE message 1307 (verifiesStack N 20 i s a m dg c t sigLen sd hash keyLen) size
        [(64, wordBytes (w p))] gas state substate rd)
      (AddressEnd (message := message) state
        (recovered dg (slice message.data (a + 3 + sd) (a + 3 + sd + N))) A gas ADDRESS_COST
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 22) dg c t sigLen sd hash keyLen) size p) := by
  have hAb : A < 2 ^ 160 := hA ▸ beAt20_lt message.data (m + 134)
  have hdg := hb.digest
  unfold ADDRESS_COST at hg ⊢
  by_cases h64 : N = 64
  · subst h64
    refine HoareUnder.seq (HoareUnder.of_hoare (Triple.seq (to_call64 hfork hb hA hmem
      (gas := gas) (by omega)).toG.toHoare (Triple.seq (gas_step length_callStack (by omega))
        (Triple.of_imp fun _ h => join64 hdg h)))) (HoareUnder.consequence (call_exact hfork hpre hcode1 hdepth hb hAb hA0
          (List.mem_cons_self ..) (by simp [input64, size_word]) hp hp' hmem
          (g := gas - 277 - 2) (by omega) (by omega)) (fun _ h => h) fun e h => ?_)
    exact AddressEnd.lift (d := 279) (recovered_64 hfit).symm (by omega) (by omega) (by omega) h
  by_cases h65 : N = 65
  · subst h65
    refine HoareUnder.seq (HoareUnder.of_hoare (Triple.seq (to_call65 hfork hb hA hmem
      (gas := gas) (by omega)).toG.toHoare (Triple.seq (gas_step length_callStack (by omega))
        (Triple.of_imp fun _ h => join65 hdg h)))) (HoareUnder.consequence (call_exact hfork hpre hcode1 hdepth hb hAb hA0
          (List.mem_cons_self ..) (by simp [input65, size_word]) hp hp' hmem
          (g := gas - 263 - 2) (by omega) (by omega)) (fun _ h => h) fun e h => ?_)
    exact AddressEnd.lift (d := 265) (recovered_65 hfit).symm (by omega) (by omega) (by omega) h
  have hsz : (slice message.data (a + 3 + sd) (a + 3 + sd + N)).size = N := by
    rw [size_slice hfit]; omega
  refine HoareUnder.of_hoare (Triple.consequence (other_refuses hfork hb hA hA0 hN h64 h65 hp hp'
    (gas := gas) (by omega)).toG.toHoare (fun _ h => h) fun e he => .inr ⟨?_, state, substate,
      ReadsAs.refl state, he⟩)
  rw [recovered_other (by omega) (by omega)]
  exact fun h => hA0 (by simpa using h.symm)

end CompositeKeyVerifier.Recover
