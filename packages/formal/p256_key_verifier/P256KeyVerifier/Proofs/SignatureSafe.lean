import P256KeyVerifier.Proofs.SignatureOverflow
import P256KeyVerifier.Proofs.Signature

/-!
# Successful runs of verifySignature

The fallback is reachable only after an empty answer and a zero code size at the canary.
The cleared output area makes short answers insufficient for acceptance.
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


variable {bound : Nat} {runChild : MessageRunner fork Nat bound}
  {Q : Evm fork Nat → Prop} {start state : TransactionState} {substate : Substate}
  {h r s x y m size g : Nat} {rest : List U256} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {evm : Evm fork Nat}

private theorem fallbackArgs (hf : .fusaka ≤ fork) (hstack : rest.length ≤ 1010)
    (hg : 27 ≤ g) :
    HoareGA fork (Known CODE message 0x7e7 (0 :: signatureStack m y x s r h rest)
      size facts g state substate rd)
      (Known CODE message 0x800 (w FALLBACK_VERIFIER :: w m :: 160#256 :: 0 :: 32#256 ::
        signatureStack m y x s r h rest) size facts (g - 27) state substate rd) := by
  unfold signatureStack
  ggoto []

private theorem fallbackBranch (hstack : rest.length ≤ 1010) (hg : 13 ≤ g) (ok : Bool) :
    HoareGA fork (Known CODE message 0x802
      ((if ok then 1 else 0) :: signatureStack m y x s r h rest) size facts g state substate rd)
      (Known CODE message (if ok then 0x807 else 0x806)
        (signatureStack m y x s r h rest) size facts (g - 13) state substate rd) := by
  unfold signatureStack
  cases ok <;> simp only [ite_true, Bool.false_eq_true, ite_false] <;> ggoto []

private theorem finishSignature (hf : .fusaka ≤ fork) {v : U256}
    (hs : s < 2 ^ 256) (hstack : rest.length ≤ 1010) (reads : ReadsAs state start)
    (answer : v = 1 → p256Answers message start (p256Input h r s x y) = true)
    (post : ∀ b e, (b = true → s ≤ HALF_N ∧ p256Answers message start (p256Input h r s x y)) →
      After message start 0x33b (w (boolNat b) :: rest) size facts 0 e →
        Safe bound runChild Q e)
    (hk : Known CODE message 0x807 (signatureStack m y x s r h rest)
      size ((0, wordBytes v) :: facts) g state substate rd evm) : Safe bound runChild Q evm := by
  refine Safe.of_known (extra := 55) hk (signatureReturn hf hs hstack (by omega)) ?_
  intro gas last hl
  refine post _ last ?_ ⟨_, _, _, _, Nat.zero_le _, reads, hl⟩
  intro b
  obtain ⟨hle, heq⟩ := Bool.and_eq_true_iff.mp b
  exact ⟨of_decide_eq_true hle, answer (of_decide_eq_true heq)⟩

private theorem fallbackSafe (hf : .fusaka ≤ fork) (meets : Meets Runs runChild)
    (hs : s < 2 ^ 256) (hstack : rest.length ≤ 1010) (hm : 128 ≤ m) (hfacts : Below m facts)
    (hsize : size < 2 ^ 64) (top : m + 160 ≤ size) (reads : ReadsAs state start)
    (noCode : ¬HasCode start CANARY)
    (post : ∀ b e, (b = true → s ≤ HALF_N ∧ p256Answers message start (p256Input h r s x y)) →
      After message start 0x33b (w (boolNat b) :: rest) size facts 0 e →
        Safe bound runChild Q e)
    (hk : Known CODE message 0x7e7 (0 :: signatureStack m y x s r h rest)
      size ((0, wordBytes 0) :: (m, p256Input h r s x y) :: facts)
      g state substate rd evm) : Safe bound runChild Q evm := by
  refine Safe.of_known (extra := 27) hk (fallbackArgs hf hstack (by omega)) ?_
  intro gas e he
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by unfold signatureStack; evm_room) ?_ he
  intro ask gas' e' he'
  have zero := he'.2.2.2 _ List.mem_cons_self
  refine wordCall_safe (v := FALLBACK_VERIFIER) (off := 0) (p := m) (len := 160)
    (D := p256Input h r s x y) (kept := facts) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (Nat.le_trans (by decide) hf) meets
    hsize top (by omega) (by simp) p256Input_size
    (fun q hq => ⟨List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq),
      .inl (Below.bounds hm hfacts q hq).1⟩) reads ?_ he'
  rintro next ⟨g', st, ss, out, ok, hn, hr, -, mem, ans⟩
  refine Safe.of_known (extra := 13) hn (fallbackBranch hstack (by omega) ok) ?_
  intro gas'' last hl
  cases ok
  · exact invalid_safe (pc := 0x806) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hl
  · refine finishSignature hf hs hstack hr ?_ post hl
    intro hv
    rw [mem] at hv
    obtain ⟨len, out1⟩ := copied_one zero hv
    rcases ans with ⟨bad, -⟩ | ⟨msg, caller, sub, child, vm, cr, ran, err, hout⟩
    · contradiction
    have accepted : FallbackAccepting message start (p256Input h r s x y) :=
      ⟨msg, caller, sub, child, vm, cr, ran, Option.isNone_iff_eq_none.mp err,
        by rw [hout]; exact len, by rw [hout]; exact out1⟩
    simp [p256Answers, noCode, accepted]

private theorem canarySafe (hf : .fusaka ≤ fork) (meets : Meets Runs runChild)
    (hs : s < 2 ^ 256) (hstack : rest.length ≤ 1010) (hm : 128 ≤ m) (hfacts : Below m facts)
    (hsize : size < 2 ^ 64) (top : m + 160 ≤ size) (reads : ReadsAs state start)
    (post : ∀ b e, (b = true → s ≤ HALF_N ∧ p256Answers message start (p256Input h r s x y)) →
      After message start 0x33b (w (boolNat b) :: rest) size facts 0 e →
        Safe bound runChild Q e)
    (hk : Known CODE message 0x7e6 (w CANARY :: signatureStack m y x s r h rest)
      size ((0, wordBytes 0) :: (m, p256Input h r s x y) :: facts)
      g state substate .empty evm) : Safe bound runChild Q evm := by
  rcases hc : state.getCode (state.getAccount (toAddressMasked (w CANARY))).codeHash with err | c
  · exact extcodesize_missing (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hc hk
  by_cases hn : c.size % 2 ^ 256 = 0
  · have noCode : ¬HasCode start CANARY := by
      rintro ⟨other, ho, nz⟩
      have eq := Except.ok.inj (hc.symm.trans ((codeRead reads (w CANARY)).trans ho))
      exact nz (eq ▸ hn)
    have hb : Fork.berlin ≤ fork := Nat.le_trans (by decide) hf
    have cb := externalBaseCost_le hb
      (decide (toAddressMasked (w CANARY) ∉ substate.accessedAddresses))
    refine Safe.of_known (extra := 3100) hk (extcodesize_knownGA hb
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      hc rfl (by omega)) ?_
    intro gas e he
    have hz : w c.size = 0 := BitVec.eq_of_toNat_eq hn
    rw [hz] at he
    exact fallbackSafe hf meets hs hstack hm hfacts hsize top (reads.recordAccountRead _)
      noCode post he
  · refine Safe.of_known (extra := 3113) hk (signatureCanary hf hstack hc hn (by omega)) ?_
    intro gas e he
    exact finishSignature (v := 0) hf hs hstack (reads.recordAccountRead _)
      (by intro h; contradiction) post (he.mono (by
        intro q hq
        simp only [List.mem_cons] at hq ⊢
        grind))

/-- `verifySignature` at `0x7a3`, return `0x33b`, at any gas: it writes the 160 bytes of the
input at the free memory pointer `m` and the output at 0, and returns true only for `s ≤ ⌊n/2⌋`
with `p256Answers` accepting. -/
theorem verifySignature_safe (hfork : .fusaka ≤ fork) {bound : Nat}
    {runChild : MessageRunner fork Nat bound} (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {start : TransactionState} {h r s x y m size g : Nat}
    {rest : List U256} {facts : List (Nat × ByteArray)} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} {evm : Evm fork Nat}
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hm : 0x80 ≤ m) (hm' : m + 160 < 2 ^ 32) (hfacts : Below m facts)
    (hsize : size < 2 ^ 64) (hreads : ReadsAs state start)
    (hp256 : PrecompileReady message start (toAddressMasked 0x100))
    (hpost : ∀ b evm', (b = true → s ≤ HALF_N ∧ p256Answers message start (p256Input h r s x y)) →
      After message start 0x33b (w (boolNat b) :: rest) (memSize size (m + 160)) facts 0 evm' →
      Safe bound runChild Q evm')
    (hk : Known CODE message 0x7a3 (w y :: w x :: w s :: w r :: w h :: 827#256 :: rest) size facts
      g state substate rd evm) :
    Safe bound runChild Q evm := by
  by_cases hstack : rest.length ≤ 1010
  case neg => exact signatureOverflow hfork hh hr hs hx hy hm hm' hfacts hstack hk
  refine Safe.of_known (extra := 99 + growth size (m + 160)) hk
    (signatureInput hfork hh hr hs hx hy hm hm' hfacts hstack hk.2.2.1 (by omega)) ?_
  intro gas e he
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_room) ?_ he
  intro ask gas' e' he'
  have top := le_memSize' size (m + 160)
  have limit := memSize_lt (e := m + 160) (B := 2 ^ 64 - 32) (S := size)
    (by have := hk.2.2.1; omega) (by omega) (by decide)
  have zero : Holds e'.memory 0 (wordBytes 0) := he'.2.2.2 _ List.mem_cons_self
  refine wordCall_safe (v := 256) (off := 0) (p := m) (len := 160)
    (D := p256Input h r s x y) (kept := (m, p256Input h r s x y) :: facts)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (Nat.le_trans (by decide) hfork) meets (by omega) top (by omega) (by simp)
    p256Input_size ?_ hreads ?_ he'
  · intro q hq
    refine ⟨List.mem_cons_of_mem _ hq, .inl ?_⟩
    rcases List.mem_cons.mp hq with rfl | hq
    · simp; omega
    · exact (Below.bounds hm hfacts q hq).1
  rintro next ⟨g', st, ss, out, ok, hn, reads, -, mem, ans⟩
  have result : out = .empty ∨
      (precompileValid (p256Input h r s x y) = true ∧ out = word 1) :=
    ans.elim (fun h => .inl h.2) (p256_answer hfork hp256 p256Input_size)
  rcases result with rfl | ⟨hv, rfl⟩
  · have hz : loadWord next.memory 0 32 = 0 := by
      have fit := zero.1
      rw [size_wordBytes] at fit
      have hzero := zero.2
      rw [size_wordBytes, memoryReadBytes_eq_bufferBytes fit, ← wordBytes_loadWord_eq_bufferBytes]
        at hzero
      rw [mem, show memoryWrite e'.memory 0
        (ByteArray.empty.extract 0 (min 32 ByteArray.empty.size)) = e'.memory by simp [memoryWrite]]
      exact (loadWord_wordBytes _).symm.trans
        ((congrArg (fun bytes => loadWord bytes 0 32) hzero).trans (loadWord_wordBytes _))
    rw [hz] at hn
    refine Safe.of_known (extra := 20) hn (signatureEmpty hfork hstack (by omega)) ?_
    intro gas'' last hl
    exact canarySafe hfork meets hs hstack hm hfacts (by omega) top reads hpost hl
  · refine Safe.of_known (extra := 17) hn (signatureNonempty hfork hstack (by omega)) ?_
    intro gas'' last hl
    refine finishSignature (v := loadWord next.memory 0 32) hfork hs hstack reads
      (by simp [p256Answers, hv]) hpost (hl.mono ?_)
    intro q hq
    simp only [List.mem_cons] at hq ⊢
    grind

end P256KeyVerifier
