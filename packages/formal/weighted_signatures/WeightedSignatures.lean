import WeightedValidator
import WeightedSignatures.Approvals

/-! Soundness of WeightedValidator with the signatures checked by the called runtimes. -/

namespace WeightedSignatures

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic
open WeightedValidator

variable {fork : Fork} {imm : Immutables}

/-- At any gas, an error-free isValidSignatureWithSender preserves reads and returns
refusal or success with the installed weight checks and signatures on the message digest. -/
theorem message_signed (hfork : .fusaka ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {sender hash : Nat} {signature : ByteArray}
    (hcode : message.code = codeWith imm) (hdata : message.data = messageCalldata sender hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hsender : sender < 2 ^ 160) (hhash : hash < 2 ^ 256) (hsig : signature.size < 2 ^ 61)
    (hready : Ready message state) {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    ReadsAs stopped.state state ∧
      (stopped.output = messageWord false ∨ stopped.output = messageWord true ∧
        accepts (verifierAnswers message state) message.currentTarget.toU256.toNat hash
          (installed state message.currentTarget message.caller) signature ∧
        SignedMessage message state hash signature) := by
  have hf := Nat.le_trans (by decide : Fork.dencun ≤ .fusaka) hfork
  obtain ⟨reads, no | ⟨yes, valid⟩⟩ := message_sound hf hcode hdata hvalue hprecompile
    hsender hhash hsig hready.recover hrun herr
  · exact ⟨reads, .inl no⟩
  · exact ⟨reads, .inr ⟨yes, valid, signedMessage hfork hready valid⟩⟩

/--
info: 'WeightedSignatures.message_signed' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms message_signed

/-- At any gas, an error-free validateUserOp preserves reads and returns refusal or
success with the weight checks and signatures for the direct or batch digests. -/
theorem op_signed (hfork : .fusaka ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {op : PackedUserOperation} {hash : Nat}
    (hcode : message.code = codeWith imm) (hconstructor : constructorValues message.currentTarget imm)
    (hdata : message.data = opCalldata op hash) (hvalue : message.value = 0)
    (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hsize : message.data.size < 2 ^ 61)
    (hready : Ready message state) {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    ReadsAs stopped.state state ∧
      (stopped.output = opWord false ∨ stopped.output = opWord true ∧
        acceptsOp (verifierAnswers message state) state message.currentTarget message.caller
          message.blockEnv.chainId.toNat op hash ∧
        SignedOp message state op hash) := by
  have hf := Nat.le_trans (by decide : Fork.dencun ≤ .fusaka) hfork
  obtain ⟨reads, no | ⟨yes, valid⟩⟩ := op_sound hf hcode hconstructor hdata hvalue hprecompile
    hhash hsize hready.recover hrun herr
  · exact ⟨reads, .inl no⟩
  · exact ⟨reads, .inr ⟨yes, valid, signedOp hfork hready valid⟩⟩

/--
info: 'WeightedSignatures.op_signed' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms op_signed

private theorem exampleReady (data : ByteArray) (gas : Nat) :
    Ready (exampleMessage imm .fusaka data gas) P256KeyVerifier.exampleState := by
  obtain ⟨zero, recover, sha, p256, fallbackCode, canary⟩ := P256KeyVerifier.exampleAccounts
  refine ⟨⟨rfl, recover⟩, ⟨rfl, sha⟩, ⟨rfl, p256⟩, ⟨?_, zero⟩, fallbackCode, canary⟩
  intro a ha
  have eq : toAddressMasked 0 = a := Option.some.inj ha
  subst a
  rfl

private theorem exampleThreshold (m : Message .fusaka) :
    (installed P256KeyVerifier.exampleState m.currentTarget m.caller).threshold = 0 := by
  simp [installed, P256KeyVerifier.exampleState, TransactionState.ofBlock,
    TransactionState.getStorage, State.State.getStorage, State.StorageMap.slot]

/-- An empty signature in the verifier example state gives a Fusaka refusal. -/
theorem message_signed_hypotheses :
    ∃ (m : Message .fusaka) (s : TransactionState) (u : Substate) (sender hash : Nat)
        (sig : ByteArray) (e : Evm .fusaka Nat),
      (.fusaka : Fork) ≤ .fusaka ∧ m.code = codeWith imm ∧ m.data = messageCalldata sender hash sig ∧
      m.value = 0 ∧ precompileAddress .fusaka m = none ∧ sender < 2 ^ 160 ∧ hash < 2 ^ 256 ∧
      sig.size < 2 ^ 61 ∧ Ready m s ∧
      (processMessage .fusaka m s u).map Subtype.val = .ok e ∧ e.error = none ∧
      e.output = messageWord false ∧ ReadsAs e.state s := by
  let m := exampleMessage imm .fusaka (messageCalldata 0 0 .empty) 10000
  obtain ⟨e, run⟩ := zeroRun (imm := imm) (message := m) (substate := Substate.empty)
    (sender := 0) (hash := 0) (signature := .empty) (by decide) rfl rfl rfl rfl
    (Nat.two_pow_pos _) (Nat.two_pow_pos _) (Nat.two_pow_pos _) (exampleThreshold m)
    (by change 7613 ≤ 10000; decide)
  exact ⟨m, _, .empty, 0, 0, .empty, e, by decide, rfl, rfl, rfl, rfl, Nat.two_pow_pos _,
    Nat.two_pow_pos _, Nat.two_pow_pos _, exampleReady _ _, run⟩

/--
info: 'WeightedSignatures.message_signed_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms message_signed_hypotheses

/-- The replayable example operation gives a Fusaka refusal in the same state. -/
theorem op_signed_hypotheses :
    ∃ (values : Immutables) (m : Message .fusaka) (s : TransactionState) (u : Substate)
        (op : PackedUserOperation) (hash : Nat) (e : Evm .fusaka Nat),
      (.fusaka : Fork) ≤ .fusaka ∧ m.code = codeWith values ∧ constructorValues m.currentTarget values ∧
      m.data = opCalldata op hash ∧ m.value = 0 ∧ precompileAddress .fusaka m = none ∧
      hash < 2 ^ 256 ∧ m.data.size < 2 ^ 61 ∧ Ready m s ∧
      (processMessage .fusaka m s u).map Subtype.val = .ok e ∧ e.error = none ∧
      e.output = opWord false ∧ ReadsAs e.state s := by
  let values : Immutables := ⟨0, 1, keccak "WeightedValidator".toUTF8, keccak "0.0.1".toUTF8,
    keccak (domainBytes 0 1)⟩
  let m := exampleMessage values .fusaka (opCalldata exampleOp 0) 15000
  obtain ⟨e, run⟩ := exampleOpRunAt (imm := values) (message := m) (substate := Substate.empty)
    (by decide) rfl rfl rfl rfl (exampleThreshold m) (Nat.le_refl _)
  refine ⟨values, m, _, .empty, exampleOp, 0, e, by decide, rfl, ⟨rfl, rfl, rfl, rfl⟩,
    rfl, rfl, rfl, Nat.two_pow_pos _, ?_, exampleReady _ _, run⟩
  change (opCalldata exampleOp 0).size < 2 ^ 61
  simp only [opCalldata, opTuple, ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
  decide

/--
info: 'WeightedSignatures.op_signed_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms op_signed_hypotheses

end WeightedSignatures
