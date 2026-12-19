import P256KeyVerifier.Proofs.Solady
import P256KeyVerifier.Proofs.Signature
import P256KeyVerifier.Proofs.SignatureSafe
import P256KeyVerifier.Proofs.WebauthnRun
import BytecodeLogic.Sha256Call

/-!
# Solady's WebAuthn.verify

The checks, both SHA-256 calls and the signature decision run from 0xc0d to 0x950.
Empty return data from the second call leads to INVALID.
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

section
variable {bound : Nat} {runner : MessageRunner fork Nat bound} {Q : Evm fork Nat → Prop}
  {start state : TransactionState} {sub : Substate} {e : Evm fork Nat}
  {x y h r s size g L T : Nat} {cached : U256} {rest : List U256}
  {facts : List (Nat × ByteArray)} {a t : ByteArray}

private theorem zeroOutput {input out : ByteArray} {ok : Bool}
    (hz : ZeroReady message start) (ans : WordAnswer message start 0 input out ok) :
    out = .empty := by
  obtain ⟨msg, st, ss, child, ⟨code, route, hc, hr, hm⟩, reads, ran, -, ho⟩ := ans
  change st.getCode (st.getAccount (toAddressMasked 0)).codeHash = .ok code at hc
  rw [codeHash_of_readsAs reads hz.2] at hc
  have empty : code = .empty := by
    simp [TransactionState.getCode] at hc
    exact hc.symm
  subst code
  rcases route with _ | ⟨d, c⟩
  case some => exact absurd hr.2.1 (by simp [delegatedAddress, isValidDelegation, DELEGATION_SIZE])
  have noPre : precompileAddress fork msg = none := by
    rw [hm]
    cases he : message.txEnv.precompiles (toAddressMasked 0#256) with
    | none => simp [precompileAddress, routeAddr, he]
    | some addr => simp [precompileAddress, routeAddr, he, hz.1 addr he]
  have noValue : ¬(msg.shouldTransferValue = true ∧ msg.value ≠ 0) := by rw [hm]; simp
  have codeEmpty : msg.code = .empty := by rw [hm]; rfl
  have ended := processMessage_map_val (Meter := Nat) (state := st) (substate := ss)
    (meter := GasMeter.start msg.gas msg.reservoir)
    (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start _ _)) noValue noPre
    (runFrame_startFrame_of_code_empty codeEmpty)
  rw [ran] at ended
  rw [← ho, Except.ok.inj ended]
  rfl

-- The two flag values select different MLOAD offsets before the same INVALID.
set_option maxHeartbeats 1600000 in
private theorem emptyDigest (hf : .fusaka ≤ fork) {flag : U256}
    (hf' : flag.toNat ≤ 1) (hr : rest.length + 24 ≤ 1024)
    (hz : size < 2 ^ 64) (hi : authAt T + 32 + L + 32 ≤ size)
    (hk : Known CODE message 0xd0b (flag :: soladySaved x y L T cached rest)
      size facts g state sub .empty e) : Safe bound runner Q e := by
  refine Safe.of_fault_prefix (extra := 50) hk ?_
  have hlo : 96 ≤ authAt T := by unfold authAt CLIENT_DATA_AT; omega
  unfold soladySaved soladyRest
  have eq : w flag.toNat = flag := by simp [w]
  rw [← eq]
  refine Triple.seq (mload_insideGA (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) (by omega)) ?_
  refine Triple.exists_pre fun v => ?_
  gstep
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega)
    (by omega)) ?_
  gstep
  gstep
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  gstep
  gstep
  gstep
  gstep
  refine Triple.of_imp fun _ hn k low he => ?_
  rw [he] at hn
  exact invalid_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (Known.of_addGas hn).2

private theorem soladyJoinInput {out rd : ByteArray} {stack : List U256} {pc : Nat}
    (hk : Known CODE message pc stack size
      ((authAt t.size + 32 + a.size, out) :: (CLIENT_DATA_AT + 32, clientData h t) ::
        (authAt t.size + 32, a) :: soladyWords r s a.size t.size) g state sub rd e) :
    Known CODE message pc stack size
      ((authAt t.size + 32, a ++ out) :: (authAt t.size + 32 + a.size, out) ::
        (CLIENT_DATA_AT + 32, clientData h t) :: (authAt t.size + 32, a) ::
        soladyWords r s a.size t.size) g state sub rd e := by
  refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact (hk.2.2.2 _ (by right; right; left)).append (hk.2.2.2 _ (by left))
  exact hk.2.2.2 _ hq


private theorem soladyBounds (hs : soladyFmp L T + 107 ≤ size) :
    33 ≤ size ∧ CLIENT_DATA_AT + 32 + (79 + T) ≤ size ∧
    authAt T + 32 + L + 32 ≤ size := by
  unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded at *
  omega

private theorem soladyFail (hf : .fusaka ≤ fork) (meets : Meets Runs runner)
    (hz : ZeroReady message start) (reads : ReadsAs state start)
    (hr : rest.length + 64 ≤ 1024) (hs : size < 2 ^ 64)
    (hi : soladyFmp a.size t.size + 107 ≤ size)
    (hk : Known CODE message 0xd06
      (0 :: w (authAt t.size + 32) :: w (a.size + 32) :: 1#256 :: 32#256 ::
        soladySaved x y a.size t.size cached rest)
      size (soladyInputs h r s a t cached) g state sub .empty e) : Safe bound runner Q e := by
  obtain ⟨lo, -, top⟩ := soladyBounds hi
  refine Safe.of_known (extra := SOLADY_TARGET_GAS) hk
    (solady_target (ok := false) hf (by simp [soladySaved, soladyRest]; omega) (by omega)) ?_
  intro gas next hn
  have hj := soladyJoinInput (out := wordBytes cached) (h := h) (a := a) (t := t)
    (r := r) (s := s) hn
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by simp [soladySaved, soladyRest, STACK_LIMIT]; omega) ?_ hj
  intro ask gas' call hc
  refine wordCall_safe (v := 0) (off := 1) (D := a ++ wordBytes cached) (kept := [])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (Nat.le_trans (by decide) hf) meets hs (by omega) lo (by left)
    (by rw [ByteArray.size_append, size_wordBytes]) (by simp) reads ?_ hc
  rintro last ⟨_, _, _, out, b, hl, -, -, -, ans⟩
  have he : out = .empty := ans.elim (fun h => h.2) (zeroOutput hz)
  subst out
  exact emptyDigest hf (by cases b <;> decide) (by omega) hs top hl

private theorem soladyEquiv {p : ByteArray → Bool} :
    PasskeyOk p x y h r s a t ↔ soladyOk a t = true ∧ s ≤ HALF_N ∧
      p (p256Input (beAt (sha256 (a ++ sha256 (clientData h t))) 0 32) r s x y) = true := by
  simp only [PasskeyOk, soladyOk, quoted, Bool.and_eq_true, decide_eq_true_eq, and_assoc]

end

/-- At any gas, a normal return from WebAuthn.verify accepts only a valid passkey. -/
theorem solady_safe (hfork : .fusaka ≤ fork) {bound : Nat}
    {runChild : MessageRunner fork Nat bound} (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {start : TransactionState} {h r s x y size g : Nat}
    {authenticatorData tail : ByteArray} {rest : List U256} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} {evm : Evm fork Nat}
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hn : authenticatorData.size + tail.size < 2 ^ 31)
    (hsize : size ≤ soladyFmp authenticatorData.size tail.size + 31)
    (hroom : rest.length + 64 ≤ 1024) (hreads : ReadsAs state start)
    (hsha : PrecompileReady message start (toAddressMasked 2)) (hzero : ZeroReady message start)
    (hp256 : PrecompileReady message start (toAddressMasked 0x100))
    (hpost : ∀ b evm', (b = true → PasskeyOk (p256Answers message start) x y h r s
        authenticatorData tail) →
      (∃ size' facts', FreeMemory (memoryTop (66 + authenticatorData.size + tail.size)) size'
        facts' ∧
        facts' = [(64, wordBytes (w (soladyFmp authenticatorData.size tail.size + 108)))] ∧
        After message start 0x950 (w (boolNat b) :: rest) size' facts' 0 evm') →
      Safe bound runChild Q evm')
    (hk : Known CODE message 0xc0d
      (w y :: w x :: w (structAt authenticatorData.size tail.size) :: 1#256 ::
        w (challengeAt authenticatorData.size tail.size) :: 2384#256 :: rest)
      size (soladyFacts h r s authenticatorData tail) g state substate rd evm) :
    Safe bound runChild Q evm := by
  have hi := le_memSize' size (soladyFmp authenticatorData.size tail.size + 107)
  obtain ⟨lo, fit, top⟩ := soladyBounds hi
  obtain ⟨hm, hm', hz, below, -, free⟩ := solady_memory hsize hn
  refine Safe.of_fault_prefix
    (extra := SOLADY_CHECK_GAS + growth size (soladyFmp authenticatorData.size tail.size + 107))
    hk ?_
  refine Triple.seq (solady_check hfork hh hr hs hn (by omega) hsize (by omega)) ?_
  refine Triple.of_imp fun _ ⟨_, _, ready⟩ k low he => ?_
  rw [he] at ready
  rcases ready with ⟨_, mem, fail⟩ | ⟨ok, cached, call⟩
  · exact hpost false low (by simp)
      ⟨_, _, mem, rfl, _, _, _, _, Nat.zero_le _, hreads, (Known.of_addGas fail).2⟩
  have first := (Known.of_addGas call).2
  unfold soladyCalls at first
  refine shaCall_safe (input := clientData h tail) meets (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hsha hreads (by right; left)
    (solady_client_size h tail) fit top hz (by simp [soladySaved, soladyRest]; omega) ?_
    (fun _ _ _ _ reads => soladyFail hfork meets hzero reads hroom hz hi) first
  intro gas st ss e reads h1
  rw [solady_first_keep] at h1
  refine Safe.of_known (extra := SOLADY_TARGET_GAS) (soladyJoinInput h1)
    (solady_target (ok := true) hfork (by simp [soladySaved, soladyRest]; omega) (by omega)) ?_
  intro gas' next h2
  refine shaCall_safe (input := authenticatorData ++ sha256 (clientData h tail)) meets
    (Nat.le_trans (by decide) hfork) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hsha reads (by left) (by rw [ByteArray.size_append, sha256_size]) (by omega) lo hz
    (by simp [soladySaved, soladyRest]; omega) ?_
    (fun _ _ _ _ _ => emptyDigest hfork (by decide) (by omega) hz top) h2
  intro gas'' st' ss' result reads' h3
  have ha : 33 ≤ authAt tail.size + 32 := by unfold authAt CLIENT_DATA_AT; omega
  rw [keep_cons_hi ha, solady_second_keep] at h3
  refine Safe.of_known (extra := SOLADY_DIGEST_GAS) (h3.mono ?_)
    (solady_digest (r := r) (s := s) (out₁ := sha256 (clientData h tail)) hfork
      (sha256_size _) (sha256_size _) hn (by omega) (by omega)) ?_
  · intro q hq
    simp only [List.mem_cons] at hq ⊢
    grind
  intro _ _ hd
  refine verifySignature_safe hfork meets (beAt32_lt _ _) hr hs hx hy hm hm' below hz
    reads' hp256 ?_ hd
  rintro b _ hb ⟨_, _, _, _, _, finalReads, ret⟩
  refine Safe.of_known (extra := SOLADY_EXIT_GAS) ret (solady_exit (by omega)) ?_
  intro _ last hl
  exact hpost b last (fun yes => soladyEquiv.mpr ⟨ok, hb yes⟩)
    ⟨_, _, free, rfl, _, _, _, _, Nat.zero_le _, finalReads, hl⟩

private theorem soladyFilter (h r s : Nat) (a t : ByteArray) (cached : U256) :
    (soladyInputs h r s a t cached).filter (Apart (authAt t.size + 32 + a.size) 32) =
      (CLIENT_DATA_AT + 32, clientData h t) :: (authAt t.size + 32, a) ::
        soladyWords r s a.size t.size := by
  have ha : 96 ≤ authAt t.size := by unfold authAt CLIENT_DATA_AT; omega
  have hb : authAt t.size + 32 + a.size + 32 ≤ structAt a.size t.size := by
    unfold structAt challengeAt passkeyFmp padded; omega
  have hc : CLIENT_DATA_AT + 32 + (79 + t.size) ≤ authAt t.size + 32 + a.size := by
    unfold authAt; omega
  simp [soladyInputs, soladyWords, Apart, size_wordBytes, solady_client_size, hc,
    show 96 ≤ authAt t.size + 32 + a.size by omega,
    show authAt t.size + 32 + a.size + 32 ≤ structAt a.size t.size + 128 by omega,
    show authAt t.size + 32 + a.size + 32 ≤ structAt a.size t.size + 160 by omega]

private theorem soladyHashRoom (L T : Nat) :
    shaBudget (79 + T) + shaBudget (L + 32) ≤ 6380 + (L + T) := by
  unfold shaBudget wordCount ceil32 WORD_BYTES
  split <;> split <;> omega

/-- WebAuthn.verify without memory growth. The two call budgets cover 79 + T and L + 32
bytes, with n = L + T. -/
def SOLADY_GAS (n : Nat) : Nat :=
  SOLADY_CHECK_GAS + (6380 + n) + SOLADY_TARGET_GAS + SOLADY_DIGEST_GAS +
    SIGNATURE_GAS + SOLADY_EXIT_GAS

/-- Solady's `WebAuthn.verify` with enough gas and code at `CANARY`. -/
theorem solady_on (hfork : .fusaka ≤ fork) {h r s x y size g : Nat}
    {authenticatorData tail : ByteArray} {rest : List U256} {state : TransactionState}
    {substate : Substate} {rd : ByteArray}
    (hh : h < 2 ^ 256) (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hx : x < 2 ^ 256)
    (hy : y < 2 ^ 256) (hn : authenticatorData.size + tail.size < 2 ^ 31)
    (hsize : size ≤ soladyFmp authenticatorData.size tail.size + 31)
    (hroom : rest.length + 64 ≤ 1024)
    (hsha : PrecompileReady message state (toAddressMasked 2))
    (hp256 : PrecompileReady message state (toAddressMasked 0x100))
    (hcanary : HasCode state CANARY) (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hg : SOLADY_GAS (authenticatorData.size + tail.size) +
      growth size (memoryTop (66 + authenticatorData.size + tail.size)) ≤ g)
    (hgw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known CODE message 0xc0d
        (w y :: w x :: w (structAt authenticatorData.size tail.size) :: 1#256 ::
          w (challengeAt authenticatorData.size tail.size) :: 2384#256 :: rest)
        size (soladyFacts h r s authenticatorData tail) g state substate rd)
      (fun evm => ∃ b size' facts',
        (b = true ↔ PasskeyOk precompileValid x y h r s authenticatorData tail) ∧
        FreeMemory (memoryTop (66 + authenticatorData.size + tail.size)) size' facts' ∧
        facts' = [(64, wordBytes (w (soladyFmp authenticatorData.size tail.size + 108)))] ∧
        After message state 0x950 (w (boolNat b) :: rest) size' facts'
          (g - SOLADY_GAS (authenticatorData.size + tail.size) -
            growth size (memoryTop (66 + authenticatorData.size + tail.size)) +
            growth size' (memoryTop (66 + authenticatorData.size + tail.size))) evm) := by
  intro bound runner meets evm hk within
  unfold SOLADY_GAS at hg ⊢
  let L := authenticatorData.size
  let T := tail.size
  let m := soladyFmp L T
  have hi := le_memSize' size (m + 107)
  obtain ⟨lo, fit, top⟩ := soladyBounds hi
  obtain ⟨hm, hm', hz, below, -, free⟩ := solady_memory hsize hn
  have hashes := soladyHashRoom L T
  have growths : growth size (m + 107) + growth (memSize size (m + 107)) (m + 108 + 160)
      ≤ growth size (memoryTop (66 + L + T)) := by
    rw [growth_pair hk.2.2.1 (by omega)]
    obtain ⟨_, _, _, limit, _⟩ := free
    have le := Nat.le_trans (le_memSize' (memSize size (m + 107)) (m + 108 + 160)) limit
    exact Nat.sub_le_sub_right (memoryGasCost_mono (memSize_mono le)) _
  dsimp only [m, L, T] at growths hashes hi lo fit top
  obtain ⟨growA, growB⟩ := webauthn_run_reserve hk.2.2.1 free
  obtain ⟨first, re, gas, minGas, ready⟩ :=
    (solady_check hfork hh hr hs hn (by omega) hsize (by omega)).toG.toHoare evm hk
  have reach := re.mono (fun hs => StepBy.step (bound := bound) (runChild := runner) hs)
  rcases ready with ⟨no, mem, fail⟩ | ⟨ok, cached, call⟩
  · exact ⟨first, reach, .inl ⟨false, _, _, by rw [soladyEquiv, no]; simp,
      mem, rfl, _, _, _, _, by omega, ReadsAs.refl _, fail⟩⟩
  have cap : first.gas ≤ evm.gas := re.gasHeld_le Step.gasHeld_le
  rw [call.1.2.2.2.2.2.2.1, hk.1.2.2.2.2.2.2.1] at cap
  unfold soladyCalls at call
  obtain ⟨after, ra, post⟩ := shaCall_on (input := clientData h tail)
    (Nat.le_trans (by decide) hfork) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hsha (by right; left) (solady_client_size h tail) fit top hz
    (by simp [soladySaved, soladyRest]; omega) hdepth (by omega) (by omega)
    bound runner meets first call (Nat.le_trans (reach.gasHeld_le StepBy.gasHeld_le) within)
  have reach1 := reach.trans ra
  rcases post with ⟨gas1, st, ss, low1, high1, reads, h1⟩ | fails
  case inr => exact ⟨_, reach1, .inr fails⟩
  rw [soladyFilter] at h1
  obtain ⟨second, rb, h2⟩ := (solady_target (ok := true) hfork
    (by simp [soladySaved, soladyRest]; omega) (by omega)).toG.toHoare after (soladyJoinInput h1)
  have reach2 := reach1.trans (rb.mono fun hs => .step hs)
  have sha : PrecompileReady message st (toAddressMasked 2) :=
    ⟨hsha.1, codeHash_of_readsAs reads hsha.2⟩
  obtain ⟨result, rc, post2⟩ := shaCall_on
    (input := authenticatorData ++ sha256 (clientData h tail))
    (Nat.le_trans (by decide) hfork) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    sha (by left) (by rw [ByteArray.size_append, sha256_size]) (by omega) lo hz
    (by simp [soladySaved, soladyRest]; omega) hdepth (by omega) (by omega)
    bound runner meets second h2 (Nat.le_trans (reach2.gasHeld_le StepBy.gasHeld_le) within)
  have reach3 := reach2.trans rc
  rcases post2 with ⟨gas2, st', ss', low2, high2, reads', h3⟩ | fails
  case inr => exact ⟨_, reach3, .inr fails⟩
  have both := reads'.trans reads
  have hd := h3.mono (fewer :=
    (1, sha256 (authenticatorData ++ sha256 (clientData h tail))) ::
    (authAt T + 32 + L, sha256 (clientData h tail)) :: soladyWords r s L T) (by
      intro q hq
      rcases List.mem_cons.mp hq with rfl | hq
      · left
      apply List.mem_cons_of_mem
      refine mem_filter_apart ?_ (.inr ?_)
      · simp only [List.mem_cons] at hq ⊢
        grind
      · have ha : 96 ≤ authAt T := by unfold authAt CLIENT_DATA_AT; omega
        have hb : authAt T ≤ structAt L T := by
          unfold structAt challengeAt passkeyFmp; omega
        simp only [soladyWords, List.mem_cons, List.not_mem_nil] at hq
        rcases hq with rfl | rfl | rfl | rfl | hq <;> first | contradiction | simp
        omega)
  obtain ⟨sig, rd', hs'⟩ := (solady_digest hfork (sha256_size _) (sha256_size _) hn
    (by omega) (by omega)).toG.toHoare result hd
  have reach4 := reach3.trans (rd'.mono fun hs => .step hs)
  have canary : HasCode st' CANARY := by
    obtain ⟨c, hc, nz⟩ := hcanary
    exact ⟨c, (codeRead both (w CANARY)).trans hc, nz⟩
  obtain ⟨ret, rs, post3⟩ := verifySignature_on hfork (beAt32_lt _ _) hr hs hx hy hm hm'
    below ⟨hp256.1, codeHash_of_readsAs both hp256.2⟩ (by simp [soladyRest]; omega)
    canary hdepth (by omega) (by omega) bound runner meets sig hs'
    (Nat.le_trans (reach4.gasHeld_le StepBy.gasHeld_le) within)
  have reach5 := reach4.trans rs
  rcases post3 with ⟨_, _, _, _, left, finalReads, retFrame⟩ | fails
  case inr => exact ⟨_, reach5, .inr fails⟩
  obtain ⟨last, rl, hl⟩ := (solady_exit (by omega)).toG.toHoare ret retFrame
  refine ⟨last, reach5.trans (rl.mono fun hs => .step hs), .inl
    ⟨_, _, _, ?_, free, rfl, _, _, _, _, by omega, finalReads.trans both, hl⟩⟩
  rw [soladyEquiv, ok]
  simp only [Bool.and_eq_true, decide_eq_true_eq, true_and]

end P256KeyVerifier
