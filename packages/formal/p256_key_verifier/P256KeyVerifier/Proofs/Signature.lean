import P256KeyVerifier.Proofs.SignatureCall

/-!
# The signature decision with a canary

The code takes the precompile decision and enforces the lower half of the group order.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- Preparation, GAS, cold call, empty return, cold canary, branch and comparison. -/
def SIGNATURE_GAS : Nat := 99 + 2 + 3000 + 6900 + 20 + 3100 + 13 + 55

theorem signatureCanary {m y x s r h size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {c : ByteArray} (hf : .fusaka ≤ fork) (hstack : rest.length ≤ 1010)
    (hc : state.getCode (state.getAccount (toAddressMasked (w CANARY))).codeHash = .ok c)
    (hn : c.size % 2 ^ 256 ≠ 0) (hg : 3113 ≤ g) :
    HoareGA fork (Known CODE message 0x7e6 (w CANARY :: signatureStack m y x s r h rest)
      size facts g state substate .empty)
      (Known CODE message 0x807 (signatureStack m y x s r h rest) size facts
        (g - (externalBaseCost fork (decide (toAddressMasked (w CANARY) ∉
          substate.accessedAddresses)) + 13))
        (state.recordAccountRead (toAddressMasked (w CANARY)))
        { substate with
          accessedAddresses := substate.accessedAddresses.insert (toAddressMasked (w CANARY)) }
        .empty) := by
  have hb : Fork.berlin ≤ fork := Nat.le_trans (by decide) hf
  have bound := externalBaseCost_le hb
    (decide (toAddressMasked (w CANARY) ∉ substate.accessedAddresses))
  have nz : w c.size ≠ 0 := fun h => hn (congrArg BitVec.toNat h)
  unfold signatureStack
  refine Triple.seq (extcodesize_knownGA hb (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hc rfl (by omega)) ?_
  gstep
  exact Known.of_atGA fun _ => jumpi_takenGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega) nz
    (by evm_dest [CODE, CODE_NAT, CODE_SIZE])

theorem signatureFacts {m : Nat} {facts : List (Nat × ByteArray)} {input : ByteArray}
    (hm : 128 ≤ m) (hf : Below m facts) :
    ∀ q ∈ (0, wordBytes (1 : U256)) :: facts,
      q ∈ callFacts 0 32#256 (word 1) ((0, wordBytes 0) :: (m, input) :: facts) := by
  change ∀ q ∈ (0, wordBytes (1 : U256)) :: facts,
    q ∈ (0, wordBytes (1 : U256)) ::
      ((0, wordBytes 0) :: (m, input) :: facts).filter (Apart 0 32)
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact List.mem_cons_self ..
  exact List.mem_cons_of_mem _ (List.mem_filter.mpr
    ⟨List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq),
      by simp [Apart, (Below.bounds hm hf q hq).1]⟩)

/-- `verifySignature` with enough gas and code at `CANARY`: P256VERIFY's decision. -/
theorem verifySignature_on (hfork : .fusaka ≤ fork) {h r s x y m size g : Nat}
    {rest : List U256} {facts : List (Nat × ByteArray)} {state : TransactionState}
    {substate : Substate} {rd : ByteArray}
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hm : 0x80 ≤ m) (hm' : m + 160 < 2 ^ 32) (hfacts : Below m facts)
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    (hstack : rest.length ≤ 1010)
    (hcanary : HasCode state CANARY) (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : SIGNATURE_GAS + growth size (m + 160) ≤ g) (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0x7a3 (w y :: w x :: w s :: w r :: w h :: 827#256 :: rest) size facts
        g state substate rd)
      (After message state 0x33b
        (w (boolNat (decide (s ≤ HALF_N) && precompileValid (p256Input h r s x y))) :: rest)
        (memSize size (m + 160)) facts (g - SIGNATURE_GAS - growth size (m + 160))) := by
  intro bound runner meets evm hk within
  unfold SIGNATURE_GAS at hg ⊢
  obtain ⟨a, reach, ha⟩ := (signatureInput hfork hh hr hs hx hy hm hm' hfacts hstack
    hk.2.2.1 (by omega)).toG.toHoare evm hk
  have top := le_memSize' size (m + 160)
  have first := p256Call_on (pc := 0x7cf) (b := 0) (m := m) (g := g - 99 - growth size (m + 160))
    (input := p256Input h r s x y) (substate := substate) (rd := rd)
    (facts := (0, wordBytes 0) :: (m, p256Input h r s x y) :: facts)
    (rest := signatureStack m y x s r h rest) hfork (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hp256 (by simp) p256Input_size (by omega) top (by simp; omega) hdepth
    (by simp [signatureStack]; omega) (by omega) (by omega)
  obtain ⟨e, re, post⟩ := first bound runner meets a ha
    (by
      change a.gas ≤ bound
      change evm.gas ≤ bound at within
      rw [ha.1.2.2.2.2.2.2.1, ← hk.1.2.2.2.2.2.2.1]
      omega)
  have reaches := (reach.mono (fun hs =>
    StepBy.step (bound := bound) (runChild := runner) hs)).trans re
  rcases post with ⟨gas, st, ss, hgas, reads, he⟩ | fails
  · by_cases hv : precompileValid (p256Input h r s x y) = true
    · simp only [p256Output, hv, ite_true] at he
      obtain ⟨e', re', he'⟩ := (signatureNonempty hfork hstack (by omega)).toG.toHoare e he
      have hw := he'.mono (signatureFacts hm hfacts)
      obtain ⟨last, rl, hl⟩ := (signatureReturn hfork hs hstack (by omega)).toG.toHoare e' hw
      simp only [hv]
      exact ⟨last, reaches.trans ((re'.trans rl).mono fun h => .step h),
        .inl ⟨_, _, _, _, by omega, reads, hl⟩⟩
    · simp only [p256Output, hv] at he
      obtain ⟨c, hc, hn⟩ := hcanary
      have hc' := (codeRead reads (w CANARY)).trans hc
      obtain ⟨e', re', he'⟩ := (signatureEmpty hfork hstack (by omega)).toG.toHoare e he
      obtain ⟨e'', re'', he''⟩ := (signatureCanary hfork hstack hc' hn
        (by omega)).toG.toHoare e' he'
      have cb := externalBaseCost_le (fork := fork) (Nat.le_trans (by decide) hfork)
        (decide (toAddressMasked (w CANARY) ∉ ss.accessedAddresses))
      have hw := he''.mono (fewer := (0, wordBytes 0) :: facts) (by
        intro q hq
        change q ∈ (0, wordBytes 0) :: (m, p256Input h r s x y) :: facts
        simp only [List.mem_cons] at hq ⊢
        grind)
      obtain ⟨last, rl, hl⟩ := (signatureReturn hfork hs hstack (by omega)).toG.toHoare e'' hw
      rw [Bool.eq_false_iff.mpr hv]
      exact ⟨last, reaches.trans ((re'.trans (re''.trans rl)).mono fun h => .step h),
        .inl ⟨_, _, _, _, by omega, reads.recordAccountRead _, hl⟩⟩
  · exact ⟨e, reaches, .inr fails⟩

end P256KeyVerifier
