import P256KeyVerifier.Proofs.ProbeOverflow
import P256KeyVerifier.Proofs.ProbeReturn

/-!
# The availability probe

The fixed vector and the code lookup determine the result of the probe.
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

/-- Preparation, GAS, cold call, verification, return and cold code lookup. -/
def PROBE_GAS : Nat := 110 + 2 + 3000 + 6900 + 68 + 3100

theorem probeFacts {m : Nat} {facts : List (Nat × ByteArray)} (hm : 128 ≤ m)
    (hw : m < 2 ^ 256) (hf : Below m facts) :
    ∀ q ∈ (m, wordBytes (1 : U256)) :: facts,
      q ∈ callFacts (w m) 32#256 (word 1) ((m, probeVector) :: facts) := by
  unfold callFacts
  rw [w_toNat hw]
  change ∀ q ∈ (m, wordBytes (1 : U256)) :: facts,
    q ∈ (m, wordBytes (1 : U256)) :: ((m, probeVector) :: facts).filter (Apart m 32)
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact List.mem_cons_self ..
  exact List.mem_cons_of_mem _ (List.mem_filter.mpr
    ⟨List.mem_cons_of_mem _ hq, by simp [Apart, (Below.bounds hm hf q hq).2]⟩)

/-- `hasPrecompileOrVerifier` with code at the fallback, for either answer of the probe. -/
theorem probe_on (hfork : .fusaka ≤ fork) {m size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hm : 0x80 ≤ m) (hm' : m + 160 < 2 ^ 32) (hfacts : Below m facts)
    (hstack : rest.length ≤ 1013) (hfallback : HasCode state FALLBACK_VERIFIER)
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : PROBE_GAS + growth size (m + 160) ≤ g) (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0x95f (1647#256 :: rest) size facts g state substate rd)
      (After message state 0x66f (1#256 :: rest) (memSize size (m + 160)) facts
        (g - PROBE_GAS - growth size (m + 160))) := by
  intro bound runner meets evm hk within
  unfold PROBE_GAS at hg ⊢
  obtain ⟨a, reach, ha⟩ := (probeInput hfork hm hm' hfacts hstack
    hk.2.2.1 (by omega)).toG.toHoare evm hk
  have top := le_memSize' size (m + 160)
  have hw : m < 2 ^ 256 := by omega
  have first := p256Call_on (pc := 0xdcc) (b := w m) (m := m)
    (g := g - 110 - growth size (m + 160)) (input := probeVector)
    (substate := substate) (rd := rd) (facts := (m, probeVector) :: facts)
    (rest := w m :: 0 :: 2408#256 :: 0 :: 1647#256 :: rest) hfork
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hp256 (List.mem_cons_self ..)
    p256Input_size hw top (by rw [w_toNat hw]; omega) hdepth
    (by simp; omega) (by omega) (by omega)
  obtain ⟨e, re, post⟩ := first bound runner meets a ha (by
    change a.gas ≤ bound
    change evm.gas ≤ bound at within
    rw [ha.1.2.2.2.2.2.2.1, ← hk.1.2.2.2.2.2.2.1]
    omega)
  have reaches := (reach.mono (fun hs =>
    StepBy.step (bound := bound) (runChild := runner) hs)).trans re
  rcases post with ⟨gas, st, ss, hgas, reads, he⟩ | fails
  · obtain ⟨c, hc, nz⟩ := hfallback
    have result : ∃ v, Known CODE message 0xdce
        (1 :: w m :: 0 :: 2408#256 :: 0 :: 1647#256 :: rest) (memSize size (m + 160))
        ((m, wordBytes v) :: facts) gas st ss (p256Output probeVector) e := by
      cases hv : precompileValid probeVector
      · simp only [p256Output, hv, Bool.false_eq_true, ite_false] at he ⊢
        change Known CODE message 0xdce _ _ ((m, probeVector) :: facts) _ _ _ _ _ at he
        refine ⟨w probeHash, he.1, he.2.1, he.2.2.1, ?_⟩
        intro q hq
        rcases List.mem_cons.mp hq with rfl | hq
        · have hold := he.2.2.2 (m, probeVector) List.mem_cons_self
          simp only [probeVector, p256Input] at hold
          simp only [wordBytes_w (by decide : probeHash < 2 ^ 256)]
          exact hold.left.left.left.left
        · exact he.2.2.2 q (List.mem_cons_of_mem _ hq)
      · simp only [p256Output, hv, ite_true] at he ⊢
        exact ⟨1, he.mono (probeFacts hm hw hfacts)⟩
    obtain ⟨v, hword⟩ := result
    have hc' := (codeRead reads (w FALLBACK_VERIFIER)).trans hc
    have cb := probeAccess_le (substate := ss) hfork
    obtain ⟨last, rl, hl⟩ := (probeReturn hfork hw hstack hc' (.inr nz)
      (by omega)).toG.toHoare e hword
    exact ⟨last, reaches.trans (rl.mono fun h => .step h),
      .inl ⟨_, _, _, _, by omega, reads.recordAccountRead _, hl⟩⟩
  · exact ⟨e, reaches, .inr fails⟩

private theorem probeFailed {m size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hstack : rest.length ≤ 1013) (hg : 13 ≤ g) :
    HoareGA fork (Known CODE message 0xdce
      (0 :: w m :: 0 :: 2408#256 :: 0 :: 1647#256 :: rest) size facts g state substate rd)
      (Known CODE message 0xdd2 (w m :: 0 :: 2408#256 :: 0 :: 1647#256 :: rest)
        size facts (g - 13) state substate rd) := by
  ggoto []

/-- `hasPrecompileOrVerifier` at `0x95f`, return `0x66f`, at any gas: with code at the fallback
verifier, it returns true whatever the probe of P256VERIFY answers. -/
theorem probe_safe (hfork : .fusaka ≤ fork) {bound : Nat}
    {runChild : MessageRunner fork Nat bound} (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {start : TransactionState} {m size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} {evm : Evm fork Nat}
    (hm : 0x80 ≤ m) (hm' : m + 160 < 2 ^ 32) (hfacts : Below m facts) (hsize : size < 2 ^ 64)
    (hreads : ReadsAs state start) (hfallback : HasCode start FALLBACK_VERIFIER)
    (hpost : ∀ evm', After message start 0x66f (1#256 :: rest) (memSize size (m + 160)) facts 0
      evm' → Safe bound runChild Q evm')
    (hk : Known CODE message 0x95f (1647#256 :: rest) size facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  by_cases hstack : rest.length ≤ 1013
  case neg => exact probeOverflow hfork hm hm' hfacts hstack hk
  refine Safe.of_known (extra := 110 + growth size (m + 160)) hk
    (probeInput hfork hm hm' hfacts hstack hk.2.2.1 (by omega)) ?_
  intro gas e he
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_room) ?_ he
  intro ask gas' e' he'
  have top := le_memSize' size (m + 160)
  have limit := memSize_lt (e := m + 160) (B := 2 ^ 64 - 32) (S := size)
    (by have := hk.2.2.1; omega) (by omega) (by decide)
  refine wordCall_safe (v := 256) (off := m) (p := m) (len := 160) (D := probeVector)
    (kept := facts) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (Nat.le_trans (by decide) hfork) meets
    (by omega) top (by omega) (List.mem_cons_self ..) p256Input_size
    (fun q hq => ⟨List.mem_cons_of_mem _ hq, .inr (Below.bounds hm hfacts q hq).2⟩)
    hreads ?_ he'
  rintro next ⟨g', st, ss, out, ok, hn, reads, -, -, -⟩
  cases ok
  · refine Safe.of_known (extra := 13) hn (probeFailed hstack (by omega)) ?_
    intro gas'' last hl
    exact invalid_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hl
  · obtain ⟨c, hc, nz⟩ := hfallback
    have hc' := (codeRead reads (w FALLBACK_VERIFIER)).trans hc
    refine Safe.of_known (extra := 68 + probeAccess fork ss) hn
      (probeReturn hfork (by omega) hstack hc' (.inr nz) (by omega)) ?_
    intro gas'' last hl
    exact hpost last ⟨_, _, _, _, Nat.zero_le _, reads.recordAccountRead _, hl⟩

end P256KeyVerifier
