import P256KeyVerifier.Proofs.Browser
import P256KeyVerifier.Proofs.BrowserDigest
import P256KeyVerifier.Proofs.SignatureSafe
import BytecodeLogic.Sha256Call
import BytecodeLogic.EmptyCopy

/-!
# The browser signature branch

The branch hashes the message word, checks the curve and verifies the signature.
A failed SHA-256 call takes the empty revert path.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Cryptography.Hash (sha256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

private theorem browserFailure (hf : .fusaka ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} {Q : Evm fork Nat → Prop}
    {x y sO h kL kO g : Nat} {state : TransactionState} {ss : Substate}
    {facts : List (Nat × ByteArray)} {e : Evm fork Nat}
    (hk : Known CODE message 0x106 (0 :: browserTail x y sO h kL kO)
      256 facts g state ss .empty e) : Safe bound runner Q e := by
  have hb : Fork.byzantium ≤ fork := Nat.le_trans (by decide) hf
  have branch : HoareGA fork (Known CODE message 0x106 (0 :: browserTail x y sO h kL kO)
      256 facts (g + 28) state ss .empty)
      (Known CODE message 0x110 (0 :: 0 :: 0 :: 1 :: browserTail x y sO h kL kO)
        256 facts g state ss .empty) := by
    unfold browserTail localsStack argsStack
    ggo []
    refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA hb
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by omega) (by evm_room)) ?_
    simp only [Nat.reduceAdd, Nat.sub_sub]
    refine Triple.seq (Known.of_atGA fun _ => push0GA (Nat.le_trans (by decide) hf)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by omega) (by evm_room)) ?_
    refine Triple.seq (Known.of_atGA fun _ => push0GA (Nat.le_trans (by decide) hf)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by omega) (by evm_room)) ?_
    simp only [Nat.sub_sub, Nat.reduceAdd, Nat.add_sub_cancel]
    exact Triple.of_imp fun _ h => h
  refine Safe.of_known hk branch ?_
  intro gas a ha
  refine empty_copy_safe hb (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) ?_ ha
  intro gas' a' ha'
  have tail : HoareGA fork (Known CODE message 0x111 (1 :: browserTail x y sO h kL kO)
      256 facts (gas' + 4) state ss .empty)
      (Known CODE message 0x113 (0 :: 0 :: 1 :: browserTail x y sO h kL kO)
        256 facts gas' state ss .empty) := by
    unfold browserTail localsStack argsStack
    refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA hb
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by omega) (by evm_room)) ?_
    simp only [Nat.reduceAdd]
    refine Triple.seq (Known.of_atGA fun _ => push0GA (Nat.le_trans (by decide) hf)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by omega) (by evm_room)) ?_
    simp only [Nat.sub_sub, Nat.reduceAdd, Nat.add_sub_cancel]
    exact Triple.of_imp fun _ h => h
  refine Safe.of_known ha' tail ?_
  intro gas'' last hl
  refine Safe.of_hoare (revert_none hb (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE])) ?_ hl.1
  rintro _ ⟨hr, herr⟩
  exact Safe.of_failed ⟨hr, by rw [herr.2.1]; simp⟩

/-- The non-expansion budget includes the forwarding allowance for SHA-256. -/
def BROWSER_GAS : Nat :=
  BROWSER_COPY_GAS + shaBudget 32 + BROWSER_DIGEST_GAS + SIGNATURE_GAS + BROWSER_EXIT_GAS

/-- The branch of a 64-byte signature at `0x0a9`, to `0x140`, at any gas: the SHA-256 of the
hash, `isValidPublicKey`, then `verifySignature`. -/
theorem browser_safe (hfork : .fusaka ≤ fork) {bound : Nat}
    {runChild : MessageRunner fork Nat bound} (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {start : TransactionState} {x y sO h kL kO g : Nat}
    {signature : ByteArray} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {evm : Evm fork Nat}
    (hh : h < 2 ^ 256) (hx : x < 2 ^ 256) (hy : y < 2 ^ 256) (hsO : sO < 2 ^ 64)
    (hsig : slice message.data sO (sO + 64) = signature) (hreads : ReadsAs state start)
    (hsha : PrecompileReady message start (toAddressMasked 2))
    (hp256 : PrecompileReady message start (toAddressMasked 0x100))
    (hpost : ∀ b evm', (b = true → browserAccepts (p256Answers message start) x y h signature) →
      (∃ size' facts', FreeMemory (memoryTop 64) size' facts' ∧
        After message start 0x140 (w (boolNat b) :: localsStack 1 y x 64 sO h kL kO) size'
          facts' 0 evm') →
      Safe bound runChild Q evm')
    (hk : Known CODE message 0x0a9 (localsStack 1 y x 64 sO h kL kO) 96
      [(64, wordBytes (w 0x80))] g state substate rd evm) :
    Safe bound runChild Q evm := by
  refine Safe.of_known (extra := BROWSER_COPY_GAS + growth 96 256) hk
    (browser_copy hfork hh (by omega)) ?_
  intro gas a ha
  refine shaCall_safe (p := 192) (len := 32) (off := 192) (input := word h)
    meets (Nat.le_trans (by decide) hfork) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hsha hreads (by left) (size_word _) (by decide) (by decide) (by decide)
    (by simp [browserTail, localsStack, argsStack])
    ?_ (fun _ _ _ _ _ hn => browserFailure hfork hn) ha
  intro gas' st ss e reads he
  have he' := he.mono (fewer := [(192, sha256 (word h)), (64, wordBytes (w 192))]) (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | hq
    · exact List.mem_cons_self ..
    exact List.mem_cons_of_mem _ (by
      rw [List.mem_singleton.mp hq]
      exact mem_keep_of_mem_filter (List.mem_filter.mpr ⟨by right; left, by decide⟩)))
  obtain ⟨next, reach, ⟨k, g', _, branch⟩ | failed⟩ :=
    HoareGA.low (browser_digest hfork hx hy hsO hsig (sha256_size (word h))
      (g := gas' + BROWSER_DIGEST_GAS) (by omega)) e
      ⟨BROWSER_DIGEST_GAS, Known.addGas he'⟩
  · refine Safe.of_reaches (reach.mono fun step => .step step) ?_
    obtain ⟨below, free, final⟩ := browser_memory (size := 256) (by decide)
    rcases branch with ⟨_, hn⟩ | ⟨_, hn⟩
    · exact hpost false next (by simp) ⟨_, _, free, _, _, _, _, Nat.zero_le _, reads,
        (Known.of_addGas hn).2⟩
    refine verifySignature_safe hfork meets (beAt32_lt _ _) (beAt32_lt _ _) (beAt32_lt _ _)
      hx hy (by decide) (by decide) below (by decide) reads hp256 ?_ (Known.of_addGas hn).2
    rintro b last ok ⟨_, _, _, _, _, hr, hl⟩
    refine Safe.of_known (extra := BROWSER_EXIT_GAS) hl (browser_exit (by omega)) ?_
    exact fun _ endFrame hend => hpost b endFrame ok
      ⟨_, _, final, _, _, _, _, Nat.zero_le _, hr, hend⟩
  · exact Safe.of_reaches (reach.mono fun step => .step step) (Safe.of_failed failed)

/-- The branch of a 64-byte signature with enough gas and code at `CANARY`, for a key on the
curve. -/
theorem browser_on (hfork : .fusaka ≤ fork) {x y sO h kL kO g : Nat} {signature : ByteArray}
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hh : h < 2 ^ 256) (hx : x < 2 ^ 256) (hy : y < 2 ^ 256) (hsO : sO < 2 ^ 64)
    (hsig : slice message.data sO (sO + 64) = signature) (hcurve : curve x y = true)
    (hsha : PrecompileReady message state (toAddressMasked 2))
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    (hcanary : HasCode state CANARY) (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : BROWSER_GAS + growth 96 (memoryTop 64) ≤ g) (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0x0a9 (localsStack 1 y x 64 sO h kL kO) 96
        [(64, wordBytes (w 0x80))] g state substate rd)
      (fun evm => ∃ b size' facts',
        (b = true ↔ browserAccepts precompileValid x y h signature) ∧
        FreeMemory (memoryTop 64) size' facts' ∧
        After message state 0x140 (w (boolNat b) :: localsStack 1 y x 64 sO h kL kO) size'
          facts' (g - BROWSER_GAS - growth 96 (memoryTop 64)) evm) := by
  intro bound runner meets evm hk within
  unfold BROWSER_GAS at hg ⊢
  have growthBound : growth 96 256 + growth 256 (224 + 160) ≤ growth 96 (memoryTop 64) :=
    by decide
  obtain ⟨a, ra, ha⟩ := (browser_copy hfork hh (by omega)).toG.toHoare evm hk
  have call := shaCall_on (pc := 0x104) (code := CODE) (p := 192) (len := 32) (off := 192)
    (input := word h) (size := 256) (facts := [(192, word h), (64, wordBytes (w 192))])
    (rest := browserTail x y sO h kL kO) (g := g - (BROWSER_COPY_GAS + growth 96 256))
    (sub := substate) (rd := rd) (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hsha (by left) (size_word _)
    (by decide) (by decide) (by decide) (by simp [browserTail, localsStack, argsStack])
    hdepth (by omega) (by omega)
  change evm.gas ≤ bound at within
  have initial : evm.gas = g := hk.1.2.2.2.2.2.2.1
  obtain ⟨e, re, post⟩ := call bound runner meets a ha
    (Nat.le_trans (show a.gas ≤ evm.gas from ra.gasHeld_le Step.gasHeld_le) within)
  have prefixReach := (ra.mono (fun hs =>
    StepBy.step (bound := bound) (runChild := runner) hs)).trans re
  rcases post with ⟨gas, st, ss, lower, upper, reads, he⟩ | fails
  · have he' := he.mono (fewer := [(192, sha256 (word h)), (64, wordBytes (w 192))]) (by
      intro q hq
      rcases List.mem_cons.mp hq with rfl | hq
      · exact List.mem_cons_self ..
      rw [List.mem_singleton.mp hq]
      exact List.mem_cons_of_mem _ (List.mem_filter.mpr ⟨by right; left, by decide⟩))
    obtain ⟨next, rn, g', hg', branch⟩ :=
      (browser_digest hfork hx hy hsO hsig (sha256_size (word h))
        (by omega)).toG.toHoare e he'
    rcases branch with ⟨bad, _⟩ | ⟨_, hn⟩
    · simp [hcurve] at bad
    have le : next.gas ≤ e.gas := rn.gasHeld_le Step.gasHeld_le
    have gasE : e.gas = gas := he.1.2.2.2.2.2.2.1
    have gasN : next.gas = g' := hn.1.2.2.2.2.2.2.1
    obtain ⟨below, _, free⟩ := browser_memory (size := 256) (by decide)
    obtain ⟨code, hc, nz⟩ := hcanary
    obtain ⟨last, rl, result⟩ := verifySignature_on hfork (beAt32_lt _ _) (beAt32_lt _ _)
      (beAt32_lt _ _) hx hy (by decide) (by decide) below
      ⟨hp256.1, codeHash_of_readsAs reads hp256.2⟩
      (by simp [browserRest, localsStack, argsStack])
      ⟨code, (codeRead reads (w CANARY)).trans hc, nz⟩ hdepth (by omega) (by omega)
      bound runner meets next hn (by change next.gas ≤ bound; omega)
    have reach := prefixReach.trans ((rn.mono fun hs => .step hs).trans rl)
    rcases result with ⟨_, _, _, _, _, hr, hl⟩ | failed
    · obtain ⟨finish, rf, hf⟩ := (browser_exit (by omega)).toG.toHoare last hl
      refine ⟨finish, reach.trans (rf.mono fun hs => .step hs),
        .inl ⟨_, _, _, ?_, free, _, _, _, _, by omega, hr.trans reads, hf⟩⟩
      simp only [browserAccepts, Bool.and_eq_true, decide_eq_true_eq]
    · exact ⟨last, reach, .inr failed⟩
  · exact ⟨e, prefixReach, .inr fails⟩

end P256KeyVerifier
