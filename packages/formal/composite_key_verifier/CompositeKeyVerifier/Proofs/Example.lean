import CompositeKeyVerifier.Proofs.ExactAllSettles
import CompositeKeyVerifier.Proofs.Low
import CompositeKeyVerifier.Proofs.Top

/-!
# A verifier that accepts every call

`ACCEPT_CODE`, 39 bytes, returns the word of acceptance whatever its call data:
`PUSH32 (0x024ad318 << 224); PUSH0; MSTORE; PUSH1 0x20; PUSH0; RETURN`. Its run spends 16 gas
(`accept_run`, by EthLib's rules).

- `acceptMessage_run`: a message that the code's STATICCALL sends to a verifier whose code in the
  start state is `ACCEPT_CODE`, at an address that the transaction maps to no precompile, with 16
  gas at least, ends with no error, the word of acceptance and 16 gas less.
- `accepting_accept`, `verifierSettles_accept`: such a verifier is `Accepting` every call data, and
  settles on every call data with 16 gas or more (`VerifierSettles`).
- `acceptState`: a state whose only account is at `ACCEPT_ADDRESS` (`0x1000`) and holds
  `ACCEPT_CODE` (`acceptState_code`); address 1 holds no code there (`acceptState_recover`).
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork Address Hash32 byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState Account EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-! ## The code -/

/-- The code of the verifier, as one big-endian number:
`PUSH32 (0x024ad318 << 224); PUSH0; MSTORE; PUSH1 0x20; PUSH0; RETURN`. -/
def ACCEPT_NAT : Nat :=
  0x7f024ad318000000000000000000000000000000000000000000000000000000005f5260205ff3

/-- The number of bytes of the code. -/
def ACCEPT_SIZE : Nat := 39

/-- The code of a verifier that returns the word of acceptance for every call. -/
def ACCEPT_CODE : ByteArray := NatCode.ofNat ACCEPT_NAT ACCEPT_SIZE

/-- The word that the code stores and returns is the word of acceptance. -/
theorem wordBytes_accept : wordBytes (w (VERIFY_SELECTOR * 2 ^ 224)) = resultWord true := by
  rw [wordBytes_w (by decide)]
  rfl

/-- From its start, with 16 gas at least, the code stops with no error, returns the word of
acceptance and keeps the state and the substate, with 16 gas less. -/
theorem accept_run (hfork : .shapella ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {gas : Nat} (hg : 16 ≤ gas) :
    Spec fork (Known ACCEPT_CODE message 0 [] 0 [] gas state substate .empty)
      (Halted false (resultWord true) (gas - 16) state substate) := by
  rw [← wordBytes_accept]
  -- PUSH32, PUSH0, MSTORE, PUSH1 and PUSH0, then RETURN of the word stored at 0.
  evm_stepK [ACCEPT_CODE, ACCEPT_NAT, ACCEPT_SIZE]
  evm_stepK [ACCEPT_CODE, ACCEPT_NAT, ACCEPT_SIZE]
  evm_stepK [ACCEPT_CODE, ACCEPT_NAT, ACCEPT_SIZE]
  evm_stepK [ACCEPT_CODE, ACCEPT_NAT, ACCEPT_SIZE]
  evm_stepK [ACCEPT_CODE, ACCEPT_NAT, ACCEPT_SIZE]
  exact return_known (by evm_code [ACCEPT_CODE, ACCEPT_NAT, ACCEPT_SIZE])
    (by evm_code [ACCEPT_CODE, ACCEPT_NAT, ACCEPT_SIZE]) List.mem_cons_self rfl

/-- The code is no delegation indicator, which has 23 bytes. -/
theorem delegatedAddress_accept : delegatedAddress ACCEPT_CODE = none := by
  simp [delegatedAddress, isValidDelegation, DELEGATION_SIZE, ACCEPT_CODE, ACCEPT_SIZE,
    NatCode.ofNat, ByteArray.size]

theorem size_resultWord_true : (resultWord true).size % 2 ^ 256 = 32 := by
  rw [resultWord, size_word]

theorem extract_resultWord_true : (resultWord true).extract 0 32 = resultWord true := by
  have h := size_word ((if true then VERIFY_SELECTOR else 0xffffffff) * 2 ^ 224)
  rw [resultWord, ← h]
  exact ByteArray.extract_zero_size

/-! ## The verifier -/

/-- A message that the code's STATICCALL sends to a verifier whose code in `start` is
`ACCEPT_CODE`, at an address that the transaction maps to no precompile, from a state that reads
as `start`, with 16 gas at least, ends with no error and the word of acceptance, with 16 gas
less. -/
theorem acceptMessage_run (hfork : .shapella ≤ fork) {top : Message fork}
    {start state : TransactionState} {verifier : Nat} {data : ByteArray} {msg : Message fork}
    {substate : Substate}
    (hcode : start.getCode
      (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash = .ok ACCEPT_CODE)
    (hpre : top.txEnv.precompiles (toAddressMasked (BitVec.ofNat 256 verifier)) = none)
    (hmsg : VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg)
    (hreads : ReadsAs state start) (hg : 16 ≤ msg.gas) :
    ∃ child : Evm fork Nat, (processMessage fork msg state substate).map Subtype.val = .ok child ∧
      child.error = none ∧ child.output = resultWord true ∧ child.gas = msg.gas - 16 := by
  obtain ⟨code, route, hget, hroute, hm⟩ := hmsg
  rw [getAccount_of_sameOutside hreads.1, hreads.2, hcode] at hget
  cases hget
  have hroute' : route = none := by
    rcases route with _ | ⟨d, c⟩
    · rfl
    · exact absurd hroute.2.1 (by simp [delegatedAddress_accept])
  subst hroute'
  have hmcode : msg.code = ACCEPT_CODE := by rw [hm]; rfl
  have hnoPre : precompileAddress fork msg = none := by
    rw [hm]
    simp [precompileAddress, routeAddr, hpre]
  have hval : ¬(msg.shouldTransferValue = true ∧ msg.value ≠ 0) := by
    rw [hm]
    simp
  obtain ⟨stopped, ⟨-, herr, hout, hgas, -⟩, hrun⟩ := processMessage_of_spec (state := state)
    (substate := substate) (accept_run hfork hg) hval hnoPre
    (known_of_at_empty (by
      rw [startState_of_shapella hfork]; exact at_startFrame hmcode state substate))
  refine ⟨stopped, ?_, herr, hout, hgas⟩
  rw [hrun, rollbackOnError_of_error_eq_none herr]

/-- A verifier whose code in `start` is `ACCEPT_CODE`, at an address that the transaction maps to
no precompile, is `Accepting` every call data: the message with 16 gas, from `start` and the empty
substate, returns the word of acceptance. -/
theorem accepting_accept (hfork : .shapella ≤ fork) {top : Message fork}
    {start : TransactionState} {verifier : Nat}
    (hcode : start.getCode
      (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash = .ok ACCEPT_CODE)
    (hpre : top.txEnv.precompiles (toAddressMasked (BitVec.ofNat 256 verifier)) = none)
    (data : ByteArray) : Accepting top start verifier data := by
  let msg : Message fork :=
    { blockEnv := top.blockEnv
      txEnv := top.txEnv
      caller := top.currentTarget
      target := some (toAddressMasked (BitVec.ofNat 256 verifier))
      currentTarget := toAddressMasked (BitVec.ofNat 256 verifier)
      gas := 16
      reservoir := 0
      value := 0
      data := data
      codeAddress := some (toAddressMasked (BitVec.ofNat 256 verifier))
      code := ACCEPT_CODE
      depth := top.depth + 1
      shouldTransferValue := true
      isStatic := true
      disablePrecompiles := false
      isCallCode := false }
  have hmsg : VerifierMessage top start (toAddressMasked (BitVec.ofNat 256 verifier)) data msg :=
    ⟨ACCEPT_CODE, none, hcode, fun _ => delegatedAddress_accept, rfl⟩
  obtain ⟨child, hrun, herr, hout, -⟩ := acceptMessage_run (substate := .empty) hfork hcode hpre
    hmsg (ReadsAs.refl start) (Nat.le_refl _)
  exact ⟨msg, start, .empty, child, hmsg, ReadsAs.refl start, hrun, herr,
    by rw [hout]; exact size_resultWord_true, by rw [hout]; exact extract_resultWord_true⟩

/-- A verifier whose code in `start` is `ACCEPT_CODE`, at an address that the transaction maps to
no precompile, settles on every call data with `need` gas, from 16. -/
theorem verifierSettles_accept (hfork : .shapella ≤ fork) {top : Message fork}
    {start : TransactionState} {verifier need : Nat} (hneed : 16 ≤ need)
    (hcode : start.getCode
      (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash = .ok ACCEPT_CODE)
    (hpre : top.txEnv.precompiles (toAddressMasked (BitVec.ofNat 256 verifier)) = none)
    (data : ByteArray) : VerifierSettles top start verifier data need := by
  refine ⟨⟨ACCEPT_CODE, none, hcode, fun _ => delegatedAddress_accept⟩, ?_⟩
  intro msg state substate hmsg hreads hg
  obtain ⟨child, hrun, herr, hout, hgas⟩ :=
    acceptMessage_run (substate := substate) hfork hcode hpre hmsg hreads (by omega)
  refine ⟨child, hrun, fun _ => by omega,
    ⟨fun _ => accepting_accept hfork hcode hpre data, fun _ => ⟨herr, ?_, ?_⟩⟩⟩
  · rw [hout]; exact size_resultWord_true
  · rw [hout]; exact extract_resultWord_true

/-! ## A state that holds it, and a key and a signature that name it -/

/-- The code hash of the account that holds `ACCEPT_CODE` in `acceptState`: a fixed word that is
not the hash of the empty code, the word of 32 zero bytes, or of 32 bytes `1` should the hash of
the empty code be the word of zeros. EthLib's state reads the code at any hash but that of the
empty code from its map of codes, whatever the hash. It is not the Keccak-256 of `ACCEPT_CODE`:
that this differs from the hash of the empty code would take evaluating Keccak-256. -/
def acceptCodeHash : Hash32 :=
  if (Vector.replicate 32 0 : Hash32) = EMPTY_CODE_HASH then Vector.replicate 32 1
  else Vector.replicate 32 0

theorem acceptCodeHash_ne : acceptCodeHash ≠ EMPTY_CODE_HASH := by
  unfold acceptCodeHash
  split
  · rename_i h
    rw [← h]
    decide
  · assumption

/-- The address of the verifier, `0x1000`, which no precompile takes. -/
def ACCEPT_ADDRESS : Address := toAddressMasked (BitVec.ofNat 256 0x1000)

/-- A state whose only account is at `ACCEPT_ADDRESS`, with no nonce, no balance and the code
`ACCEPT_CODE` at the hash `acceptCodeHash`. -/
def acceptState : TransactionState :=
  TransactionState.ofBlock
    ⟨⟨(∅ : Std.ExtTreeMap Address Account).insert ACCEPT_ADDRESS ⟨0, 0, acceptCodeHash⟩,
      ∅, (∅ : Std.ExtTreeMap Hash32 ByteArray).insert acceptCodeHash ACCEPT_CODE⟩, ∅, ∅, ∅, ∅⟩

/-- The account at `ACCEPT_ADDRESS` of `acceptState` holds `ACCEPT_CODE`. -/
theorem acceptState_code :
    acceptState.getCode (acceptState.getAccount ACCEPT_ADDRESS).codeHash = .ok ACCEPT_CODE := by
  simp [acceptState, TransactionState.ofBlock, TransactionState.getAccount,
    TransactionState.getAccountOptional, State.State.getAccountOptional, TransactionState.getCode,
    State.State.getCode, acceptCodeHash_ne]

/-- The account at address 1 of `acceptState` holds no code. -/
theorem acceptState_recover :
    (acceptState.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH := by
  have hne : ACCEPT_ADDRESS ≠ toAddressMasked 1#256 := by decide
  simp [hne, acceptState, TransactionState.ofBlock, TransactionState.getAccount,
    TransactionState.getAccountOptional, State.State.getAccountOptional,
    EthLib.Execution.State.EMPTY_ACCOUNT]

/-- A key of one member of 21 bytes, with a threshold of 1: the verifier at address `0x1000`, and
the one byte `0` as the key it checks. -/
def exampleVerifierKey : ByteArray :=
  ⟨#[1, 1, 0, 21, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10, 0, 0]⟩

/-- The signature of one entry for the member of index 0, with no bytes. -/
def exampleEntrySignature : ByteArray := ⟨#[0, 0, 0]⟩

theorem parseMembers_example :
    parseMembers exampleVerifierKey 1 2 = some [slice exampleVerifierKey 4 25] := by
  decide

theorem parseEntries_example :
    parseEntries exampleEntrySignature 0 = some [(0, slice exampleEntrySignature 3 3)] := by
  rw [parseEntries]
  simp only [show ¬exampleEntrySignature.size ≤ 0 by decide, dite_false,
    show ¬exampleEntrySignature.size < 0 + 3 + beAt exampleEntrySignature (0 + 1) 2 by decide,
    ite_false]
  rw [parseEntries]
  simp [show exampleEntrySignature.size ≤ 0 + 3 + beAt exampleEntrySignature (0 + 1) 2 by decide]
  decide

/-- For a call `top` that maps `ACCEPT_ADDRESS` to no precompile, from `acceptState`, the verifier
that `exampleVerifierKey` names settles on each call data that `verify` can send it, with 16 gas
or more, whatever the hash. -/
theorem verifiersSettle_accept (hfork : .shapella ≤ fork) {top : Message fork} {hash need : Nat}
    (hneed : 16 ≤ need) (hpre : top.txEnv.precompiles ACCEPT_ADDRESS = none) :
    VerifiersSettle top acceptState exampleVerifierKey hash exampleEntrySignature need := by
  intro i hi _ a _ _
  have hcount : (byteAtOrZero exampleVerifierKey 1).toNat = 1 := by decide
  have h0 : i = 0 := by omega
  subst h0
  have hv : beAt (keyMember exampleVerifierKey 0) 0 20 = 0x1000 := by decide
  rw [hv]
  exact verifierSettles_accept hfork hneed acceptState_code hpre _

/-- For a call `top` that maps `ACCEPT_ADDRESS` to no precompile, from `acceptState`, `accepts`
holds of `exampleVerifierKey` and `exampleEntrySignature`, for every hash, with
`verifierAnswers`: the key's one member names the verifier at `ACCEPT_ADDRESS`, which is
`Accepting` every call data. -/
theorem accepts_accept (hfork : .shapella ≤ fork) {top : Message fork}
    (hpre : top.txEnv.precompiles ACCEPT_ADDRESS = none) (hash : Nat) :
    accepts (verifierAnswers top acceptState) top.currentTarget.toU256.toNat exampleVerifierKey
      hash exampleEntrySignature := by
  refine ⟨by decide, by decide, by decide, _, _, parseMembers_example, parseEntries_example, rfl,
    trivial, ?_⟩
  intro entry hentry
  simp only [List.mem_singleton] at hentry
  subst hentry
  refine ⟨by decide, ?_⟩
  have hsz : (slice exampleVerifierKey 4 25).size = 21 := by decide
  have hv : beAt (slice exampleVerifierKey 4 25) 0 20 = 0x1000 := by decide
  simp only [List.getElem_cons_zero, signs, hsz, hv, verifierAnswers]
  exact @decide_eq_true _ (Classical.propDecidable _)
    (accepting_accept hfork acceptState_code hpre _)

end CompositeKeyVerifier
