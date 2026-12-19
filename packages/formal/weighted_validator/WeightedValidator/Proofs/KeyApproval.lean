import WeightedValidator.Proofs.VerifierFinish
import WeightedValidator.Proofs.KeyReturn

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size p pos next offset : Nat} {facts : List (Nat × ByteArray)}
  {rd sig signer signature : ByteArray} {tail : List U256} {digest ret : U256}

/-- From _verifiesKey to ERC7913.verifies, both slices come from the parsed key approval. -/
theorem keyPayload (hf : .shapella ≤ fork)
    (hd : SignatureAt message.data sig offset) (hl : sig.size < 2 ^ 61)
    (ha : nextApproval sig pos = some (.key signer signature, next))
    (hp : 128 ≤ p) (hb : p < 2 ^ 80) (ht : tail.length ≤ 50)
    (hm : ∀ x ∈ facts, 128 ≤ x.1 ∧ x.1 + x.2.size ≤ p) :
    let key := slice signer 20 signer.size
    let data := verifyCalldata key digest.toNat signature
    let len := next - pos
    Hoare fork (KnownAny (codeWith imm) message 0x3256
      (w len :: w (offset + pos) :: digest :: 0x2ff3#256 :: tail)
      size ((64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x33f8
        (w p :: w (beAt signer 0 20) :: 0x2287#256 :: verifierLocals offset pos len signer.size digest tail)
        (argumentSize size p key signature)
        ((p, wordBytes (w data.size)) :: (p + 32, data) ::
          (64, wordBytes (w (payloadEnd p key signature))) :: facts) state substate rd e ∨
        Failed e) := by
  have _ho := hd.small
  dsimp only
  unfold nextApproval at ha
  split at ha
  · split at ha <;> cases ha
  · dsimp only at ha
    split at ha
    case isFalse => cases ha
    rename_i fit
    cases ha
    let n := beAt sig (pos + 1) 2
    let stop := pos + 3 + n
    let m := beAt sig stop 2
    let len := stop + 2 + m - pos
    let owner := slice sig (pos + 3) stop
    let key := slice owner 20 owner.size
    let proof := slice sig (stop + 2) (stop + 2 + m)
    have hfit : 20 < n ∧ stop + 2 + m ≤ sig.size := fit
    have hn : n < 65536 := beAt_lt sig (pos + 1) 2
    have hlen : len = 5 + n + m := by unfold len stop; omega
    have hs : owner.size = n := by
      unfold owner
      rw [Recovery.size_slice (by omega)]
      unfold stop; omega
    have hk : key.size = n - 20 := by
      unfold key
      rw [Recovery.size_slice (Nat.le_refl _), hs]
    have hm' : proof.size = m := by unfold proof; rw [Recovery.size_slice hfit.2]; omega
    have hkfit : pos + 23 + key.size ≤ sig.size := by unfold stop at hfit; omega
    obtain ⟨kf, ke⟩ := signatureSlice hd hkfit
    obtain ⟨sf, se⟩ := signatureSlice hd hfit.2
    have he : slice sig (pos + 23) (pos + 23 + key.size) = key := by
      rw [hk]
      unfold key
      rw [hs]
      simp only [owner, slice, ByteArray.extract_extract]
      apply congrArg₂ (ByteArray.extract sig) <;> (try unfold stop) <;> omega
    rw [he] at ke
    have hpos : pos + len ≤ sig.size := by unfold stop at hfit; omega
    refine Hoare.any_seq (verifierSlice (n := n) hf hd hl hpos rfl (by omega) ht) ?_
    refine Hoare.any_seq (verifierArguments hf hd hl hpos hfit.1 (by omega) ht) ?_
    change Hoare fork (KnownAny (codeWith imm) message 0x32d5
      (w (len - (5 + n)) :: w (offset + 5 + pos + n) :: digest :: w (n - 20) :: w (offset + 23 + pos) ::
        w (beAt owner 0 20) :: 0x2287#256 :: verifierLocals offset pos len n digest tail) _ _ _ _ _) _
    rw [show len - (5 + n) = proof.size by omega, ← hk,
      show offset + 5 + pos + n = offset + (stop + 2) by unfold stop; omega,
      show offset + 23 + pos = offset + (pos + 23) by omega]
    have hm16 : m < 65536 := beAt_lt sig stop 2
    have enc := verifierEncode (imm := imm) (so := offset + (stop + 2)) (ko := offset + (pos + 23)) (digest := digest) (state := state) (substate := substate)
      (size := size) (rd := rd) (signature := proof)
      (tail := w (beAt owner 0 20) :: 0x2287#256 :: verifierLocals offset pos len n digest tail)
      hf hp hb (by simp [verifierLocals]; omega) hm (by omega) (by omega) kf ke
      (by omega) (by omega) (by rw [hm']; exact sf) (by rw [hm']; exact se)
    have locals : verifierLocals offset pos len n digest tail =
        verifierLocals offset pos len owner.size digest tail := by rw [hs]
    rw [locals] at enc ⊢
    exact enc
  · cases ha


/-- Both byte counts of a parsed key approval fit the two-byte length fields. -/
theorem keyLengths (ha : nextApproval sig pos = some (.key signer signature, next)) :
    signer.size < 65536 ∧ (slice signer 20 signer.size).size < 65536 ∧ signature.size < 65536 := by
  unfold nextApproval at ha
  split at ha
  · split at ha <;> cases ha
  · dsimp only at ha
    split at ha
    case isFalse => cases ha
    rename_i fit
    cases ha
    have hn : beAt sig (pos + 1) 2 < 65536 := beAt_lt sig _ 2
    have hm : beAt sig (pos + 3 + beAt sig (pos + 1) 2) 2 < 65536 := beAt_lt sig _ 2
    simp only [slice, ByteArray.size_extract]
    omega
  · cases ha

/-- At each key approval the encoder and the scratch space for the signer hash
use less than 2 ^ 18 bytes beyond the current free pointer. -/
theorem keyMemory (ha : nextApproval sig pos = some (.key signer signature, next)) (size p : Nat) :
    let key := slice signer 20 signer.size
    let s := memSize (memSize size (p + signer.size)) (p + signer.size + 32)
    let t := argumentSize s p key signature
    let data := verifyCalldata key digest.toNat signature
    let q := payloadEnd p key signature
    s ≤ max size (p + 2 ^ 18) ∧ p ≤ q ∧ q ≤ t ∧ t ≤ max size (p + 2 ^ 18) ∧
      p + 32 + data.size ≤ t := by
  intro key s t data q
  obtain ⟨hs, hk, hn⟩ := keyLengths ha
  change key.size < 65536 at hk
  have kp := padded_lt key.size
  have sp := padded_lt signature.size
  have low : s ≤ max size (p + 2 ^ 18) :=
    memSize_le (memSize_le (Nat.le_max_left ..) (by omega)) (by omega)
  have fit : q ≤ t := by
    unfold t argumentSize bytesSize
    refine Nat.le_trans ?_ (le_memSize' _ _)
    unfold q payloadEnd; omega
  refine ⟨low, by unfold q payloadEnd; omega, fit, ?_, ?_⟩
  · unfold t argumentSize bytesSize
    refine memSize_le (memSize_le (memSize_le (memSize_le (memSize_le (memSize_le
      (memSize_le low ?_) ?_) ?_) ?_) ?_) ?_) ?_ <;> omega
  · unfold data
    rw [size_verifyCalldata, sigOffset]
    unfold q payloadEnd at fit
    omega


/-- _recoverSigner returns zero or the hash of a key with positive weight whose
verifier accepted the parsed key, digest and signature. A failed call gives zero. -/
theorem keySigner (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets Runs runner)
    {start : State.TransactionState} (reads : ReadsAs state start)
    (hd : SignatureAt message.data sig offset) (hl : sig.size < 2 ^ 61)
    (ha : nextApproval sig pos = some (.key signer signature, next))
    (hp : 128 ≤ p) (hb : p + 2 ^ 18 < 2 ^ 80) (hi : p ≤ size) (hs : size < 2 ^ 80)
    (hm : ∀ x ∈ facts, 128 ≤ x.1 ∧ x.1 + x.2.size ≤ p)
    (ht : tail.length ≤ 35) (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true)
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (finish : ∀ st ss output frame value q t, ReadsAs st start →
      (value = 0 ∨ value = keccak signer ∧
        0 < (installed state message.currentTarget message.caller).weight
          (signerId digest.toNat (.key signer signature)) ∧
        confirmed (verifierAnswers message start) digest.toNat (.key signer signature)) →
      p ≤ q → q ≤ t → t ≤ max size (p + 2 ^ 18) →
      KnownAny (codeWith imm) message ret.toNat (value :: tail) t ((64, wordBytes (w q)) :: facts)
        st ss output frame → Safe bound runner Q frame)
    (entry : KnownAny (codeWith imm) message 0x2f8f
      (w (next - pos) :: w (offset + pos) :: digest :: message.caller.toU256 :: 0 :: ret :: tail)
      size ((64, wordBytes (w p)) :: facts) state substate rd e) : Safe bound runner Q e := by
  obtain ⟨small, grows, inside, large, fit⟩ := keyMemory (digest := digest) ha size p
  refine Safe.of_any (keyGuard hf hd hl ha hp (by omega) hi hm ht hj) ?_ entry
  rintro frame ⟨st, ss, same, branch⟩
  split at branch
  · exact finish st ss rd frame 0 p _ (same.trans reads) (.inl rfl) (Nat.le_refl _)
      (Nat.le_trans hi (Nat.le_trans (le_memSize ..) (le_memSize ..))) small branch
  · rename_i positive
    refine Safe.of_any (keyPayload hf hd hl ha hp (by omega) (by simp [guardStack]; omega) hm)
      ?_ branch
    intro before call
    unfold verifierLocals at call
    refine keyReturnFromVerifier (signer := signer) (signature := signature) hf meets
      (same.trans reads) (Nat.lt_of_le_of_lt large (by omega)) ht ?_ hj
      List.mem_cons_self (List.mem_cons_of_mem _ List.mem_cons_self) fit ?_ call
    · simp only [List.forall_mem_cons]
      exact ⟨by omega, by omega, by decide, fun x hx => by have := hm x hx; omega⟩
    · rintro final sub output after value unchanged answer ⟨gas, known⟩
      refine finish final sub output after value _ _ unchanged ?_ grows inside large
        ⟨gas, known.mono fun _ hx => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hx)⟩
      exact answer.imp_right fun h => ⟨h.1, Nat.pos_of_ne_zero positive, h.2⟩

end WeightedValidator
