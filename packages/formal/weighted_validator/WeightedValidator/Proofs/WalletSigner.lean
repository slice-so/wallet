import WeightedValidator.Proofs.WalletReturn

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic BytecodeLogic.Recovery

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size pos offset : Nat} {facts : List (Nat × ByteArray)}
  {rd sig : ByteArray} {tail : List U256} {ptr digest account ret : U256}

/-- The 65 bytes after the wallet tag give the same ECRECOVER input in the
signature and in the ABI call data. -/
theorem walletRecovery (hd : SignatureAt message.data sig offset)
    (hp : pos + 66 ≤ sig.size) (dg : Nat) :
    recovered dg (slice sig (pos + 1) (pos + 66)) =
      recoverOut (input65 message.data (offset + 1 + pos) dg) := by
  rw [show pos + 66 = pos + 1 + 65 by omega, recovered_65 (by omega)]
  unfold input65
  rw [show offset + 1 + pos + 64 = offset + (pos + 1 + 64) by omega,
    show offset + 1 + pos + 32 = offset + (pos + 1 + 32) by omega,
    show offset + 1 + pos = offset + (pos + 1) by omega,
    hd.read (pos + 1 + 64) 1 (by omega), hd.read (pos + 1) 32 (by omega),
    hd.read (pos + 1 + 32) 32 (by omega)]

/-- On a successful STATICCALL, tryRecoverCalldata selects exactly recoverOut. -/
theorem walletOutput (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 128 ≤ q.1) (ht : tail.length ≤ 51) (input : ByteArray) :
    let out := Precompiles.Ecrecover.compute input
    Hoare fork (KnownAny (codeWith imm) message 0x33e0
      (1 :: ptr :: 0 :: w 65 :: w (offset + 1 + pos) :: digest :: 0x31f0#256 :: tail)
      size (callFacts 64#256 32#256 out facts) state substate out)
      (fun e => KnownAny (codeWith imm) message 0x31f0 (w (recoverOut input) :: tail)
        size ((64, wordBytes ptr) :: facts) state substate out e ∨ Failed e) := by
  dsimp only [recoverOut]
  rcases compute_size input with empty | full
  · rw [ByteArray.size_eq_zero_iff.mp empty, ByteArray.size_empty,
      ite_eq_right (by decide : (0 : Nat) ≠ 32)]
    exact walletRead hf hs hm ht 1 0 (.inr ⟨rfl, rfl⟩)
  · rw [recoverCallFacts full, ite_eq_left full]
    have apart : facts.filter (Apart 64 32) = facts := by
      apply List.filter_eq_self.mpr
      intro q hq
      have := hm q hq
      simp [Apart, show 96 ≤ q.1 by omega]
    rw [apart]
    have h := walletRead (imm := imm) (message := message) (ptr := ptr) (pos := pos) (offset := offset) (digest := digest)
      (state := state) (substate := substate) hf hs hm ht 1
      (w (beAt (Precompiles.Ecrecover.compute input) 0 32)) (.inl full)
    rw [ite_eq_left full, wordBytes_beAt full] at h
    exact h

/-- From _recoverSigner to either caller in _verifySorted, a wallet approval returns
recovered on a successful call and zero on call failure. -/
theorem walletSigner (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets RunsPrecompile runner)
    (hp : PrecompileReady message state (toAddressMasked 1))
    (hd : SignatureAt message.data sig offset) (hl : sig.size < 2 ^ 61)
    {signature : ByteArray} {next : Nat}
    (ha : nextApproval sig pos = some (.wallet signature, next))
    (hs : 128 ≤ size) (hm : ∀ q ∈ facts, 128 ≤ q.1) (ht : tail.length ≤ 37)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true)
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (finish : ∀ st ss data frame value, ReadsAs st state →
      (value = w (recovered digest.toNat signature) ∨ value = 0) →
      KnownAny (codeWith imm) message ret.toNat (value :: tail) size ((64, wordBytes ptr) :: facts)
        st ss data frame → Safe bound runner Q frame)
    (h : KnownAny (codeWith imm) message 0x2f8f
      (w (next - pos) :: w (offset + pos) :: digest :: account :: 0 :: ret :: tail)
      size ((64, wordBytes ptr) :: facts) state substate rd e) : Safe bound runner Q e := by
  have _ho := hd.small
  refine Safe.of_any (signerEntry hf hd hl ha digest (by simp; omega)) ?_ h
  intro start entry
  unfold nextApproval at ha
  split at ha
  · split at ha
    case isFalse => cases ha
    rename_i fit
    cases ha
    rw [walletRecovery hd fit] at finish
    let rest := signerStack offset pos 66 digest (account :: 0 :: ret :: tail)
    have room : rest.length ≤ 51 := by simp [rest, signerStack]; omega
    refine Safe.of_any (walletInput (off := offset + 1 + pos) (tail := 0x31f0#256 :: rest)
      hf (by omega) hs hm ptr digest (by simp; omega)) ?_ entry
    rintro before ⟨g, ready⟩
    refine walletCall hf meets hp hs (by simp; omega) digest ?_ ?_ ready
    · intro input out stGas st ss after reads result
      refine Safe.of_any (walletOutput hf hs hm room
        (input65 message.data (offset + 1 + pos) digest.toNat)) ?_ ⟨stGas, result⟩
      intro returned hr
      exact Safe.of_any (walletExit ht hj _) (fun frame =>
        finish st ss _ frame _ reads (.inl rfl)) hr
    · intro stGas st ss after reads result
      refine Safe.of_any (walletRead (rd := .empty) hf hs hm room 0 0
        (.inr ⟨rfl, rfl⟩)) ?_ ⟨stGas, result⟩
      intro returned hr
      exact Safe.of_any (walletExit ht hj _) (fun frame =>
        finish st ss _ frame _ reads (.inr rfl)) hr
  · dsimp only at ha
    split at ha <;> cases ha
  · cases ha

end WeightedValidator
