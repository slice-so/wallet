import WeightedValidator.Installation
import WeightedValidator.Proofs.OpExample
import WeightedValidator.Proofs.OpSound
import WeightedValidator.Proofs.VerifyApprovals
import WeightedValidator.Proofs.Message
import WeightedValidator.CodeHash

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open BytecodeLogic

/-- At any gas, dispatch and ABI decoding either stop with an error or enter the body of
isValidSignatureWithSender with the supplied arguments and unchanged state and substate. -/
theorem message_entry {fork : Fork} (hfork : .shapella ≤ fork) {message : Message fork}
    (state : TransactionState) (substate : Substate) {sender hash : Nat} {signature : ByteArray}
    (hcode : message.code = codeWith imm) (hdata : message.data = messageCalldata sender hash signature)
    (hvalue : message.value = 0) (hsender : sender < 2 ^ 160) (hhash : hash < 2 ^ 256)
    (hsig : signature.size < 2 ^ 61) :
    ∃ frame, Reaches (Step fork)
        (startFrame message state substate (GasMeter.start message.gas message.reservoir)) frame ∧
      (KnownAny (codeWith imm) message 0x21a9
        [w signature.size, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
        96 [(64, wordBytes 128#256)] state substate .empty frame ∨ Failed frame) := by
  have words := messageWords sender hash signature hsender hhash hsig
  rw [← hdata] at words
  obtain ⟨sel, a, b, c, d, size⟩ := words
  have := padded_lt signature.size
  refine any_of (cost := 613) (message := message) (state := state) (substate := substate)
    (code := codeWith imm) (pc := 0) (stack := []) (size := 0) (facts := []) (rd := .empty)
    (R := KnownAny (codeWith imm) message 0x21a9
      [w signature.size, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
      96 [(64, wordBytes 128#256)] state substate .empty) (fun _ _ h => KnownAny.of_addGas h) ?_ _
    ⟨_, known_of_at_empty (at_startFrame hcode state substate)⟩
  intro gas hg
  exact Triple.consequence
    (decode hfork hvalue sel a b c d size hsender (le_padded _) (by omega) hg)
    (fun _ h => h) (fun _ h => ⟨_, h⟩)

/-- info: 'WeightedValidator.message_entry' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms message_entry

/-- info: 'WeightedValidator.op_entry' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms op_entry

/-- info: 'WeightedValidator.operationFinal' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms operationFinal

/-- A Shapella call with all four byte strings empty satisfies the entry hypotheses. -/
theorem op_entry_hypotheses :
    ∃ (message : Message .shapella) (op : PackedUserOperation) (hash : Nat),
      (.shapella : Fork) ≤ .shapella ∧ message.code = codeWith imm ∧
      message.data = opCalldata op hash ∧ hash < 2 ^ 256 ∧ message.data.size < 2 ^ 61 := by
  let op : PackedUserOperation := ⟨toAddressMasked 0, 0, .empty, .empty, 0, 0, 0, .empty, .empty⟩
  refine ⟨exampleMessage imm .shapella (opCalldata op 0) 10000, op, 0, by decide, rfl, rfl,
    Nat.two_pow_pos _, ?_⟩
  change (opCalldata op 0).size < 2 ^ 61
  simp only [opCalldata, opTuple, ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
  decide

/-- info: 'WeightedValidator.op_entry_hypotheses' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms op_entry_hypotheses

/--
info: 'WeightedValidator.opParseToLoop' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms opParseToLoop

/--
info: 'WeightedValidator.opPriorStep' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms opPriorStep

/--
info: 'WeightedValidator.opLastStep' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms opLastStep

/-- info: 'WeightedValidator.opLoop' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opLoop

/-- info: 'WeightedValidator.opVerifyUserOp' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opVerifyUserOp

/-- info: 'WeightedValidator.opMerkleHeader' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleHeader

/-- info: 'WeightedValidator.opMerkleFields' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleFields

/-- info: 'WeightedValidator.opMerkleNext' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleNext

/-- info: 'WeightedValidator.opMerkleGuard' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleGuard

/-- info: 'WeightedValidator.opMerkleRead' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleRead

/-- info: 'WeightedValidator.opMerkleAdvance' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleAdvance

/-- info: 'WeightedValidator.opMerkleExit' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleExit

/-- info: 'WeightedValidator.opBatchStart' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchStart

/-- info: 'WeightedValidator.opBatchFirst' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchFirst

/-- info: 'WeightedValidator.opBatchSecond' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchSecond

/-- info: 'WeightedValidator.exampleOpRun' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms exampleOpRun

/-- info: 'WeightedValidator.opMerklePair' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerklePair

/-- info: 'WeightedValidator.opMerkleFold' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleFold

/-- info: 'WeightedValidator.opMerkleRoot' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opMerkleRoot

/-- info: 'WeightedValidator.opBatchRoots' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchRoots

/-- info: 'WeightedValidator.opBatchEncode' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchEncode

/-- info: 'WeightedValidator.opBatchStruct' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchStruct

/-- info: 'WeightedValidator.opBatchReplay' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchReplay

/-- info: 'WeightedValidator.opBatchHashes' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchHashes

/-- info: 'WeightedValidator.opBatchSlice' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchSlice

/-- info: 'WeightedValidator.opBatchReturn' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opBatchReturn

/-- info: 'WeightedValidator.opVerifyOperations' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms opVerifyOperations

/-- info: 'WeightedValidator.op_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms op_sound

/-- info: 'WeightedValidator.op_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms op_sound_hypotheses

/-- The entry hypotheses hold for a call with an empty signature. -/
theorem message_entry_hypotheses :
    ∃ (message : Message .shapella) (sender hash : Nat) (signature : ByteArray),
      (.shapella : Fork) ≤ .shapella ∧ message.code = codeWith imm ∧
      message.data = messageCalldata sender hash signature ∧ message.value = 0 ∧
      sender < 2 ^ 160 ∧ hash < 2 ^ 256 ∧ signature.size < 2 ^ 61 := by
  exact ⟨exampleMessage imm .shapella (messageCalldata 0 0 .empty) 10000, 0, 0, .empty,
    by decide, rfl, rfl, rfl, Nat.two_pow_pos _, Nat.two_pow_pos _, Nat.two_pow_pos _⟩

/--
info: 'WeightedValidator.message_entry_hypotheses' depends on axioms: [propext, Quot.sound]
-/
#guard_msgs in #print axioms message_entry_hypotheses

/--
info: 'WeightedValidator.zeroThreshold' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms zeroThreshold

/--
info: 'WeightedValidator.selectWord' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms selectWord

/--
info: 'WeightedValidator.accepts_of_checked' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms accepts_of_checked

/-- From the Boolean returned by _verifySorted, at any gas, the frame either fails or
returns its ERC-1271 word and keeps the state and substate. -/
theorem message_return {fork : Fork} {message : Message fork} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} {p size : Nat} (hp : 128 ≤ p) (hp' : p < 2 ^ 64)
    (ok : Bool) (a b c d e f g : EthLib.Base.U256) :
    Hoare fork (KnownAny (codeWith imm) message 0x223b
      [w (if ok then 1 else 0), a, b, c, d, e, f, g, w 0x435, w 0xf551e2ee]
      size [(64, wordBytes (w p))] state substate rd)
      (fun evm => (evm.running = false ∧ evm.error = none ∧ evm.output = messageWord ok ∧
        evm.state = state ∧ evm.substate = substate) ∨ Failed evm) := by
  refine Hoare.any_seq (Q := KnownAny (codeWith imm) message 0x435
    [w ((if ok then 0x1626ba7e else 0xffffffff) * 2 ^ 224), w 0xf551e2ee]
    size [(64, wordBytes (w p))] state substate rd) ?_ ?_
  · exact any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h)
      (fun _ hg => selectWord hg ok a b c d e f g)
  · exact any_of (cost := 200 + growth size (p + 32)) (fun _ _ h => h)
      (fun _ hg => encodeResult ok hp hp' hg)

/--
info: 'WeightedValidator.message_return' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms message_return

/-- A zero threshold reaches the refusal word or an error, for any signature and gas,
from the entry to _verifySorted. -/
theorem zero_threshold_return {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {p size : Nat} (hp : 128 ≤ p) (hp' : p < 2 ^ 64)
    (len offset bound account cfg a b c d e f g : EthLib.Base.U256) :
    Hoare fork (KnownAny (codeWith imm) message 0x29ae
      [0, len, offset, bound, account, cfg, w 0x223b, a, b, c, d, e, f, g, w 0x435, w 0xf551e2ee]
      size [(64, wordBytes (w p))] state substate rd)
      (fun evm => (evm.running = false ∧ evm.error = none ∧ evm.output = messageWord false ∧
        evm.state = state ∧ evm.substate = substate) ∨ Failed evm) := by
  refine Hoare.any_seq ?_ (message_return (imm := imm) (message := message)
    (size := size) (rd := rd) hp hp' false a b c d e f g)
  exact any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h)
    (fun _ hg => zeroThreshold hfork hg len offset bound account cfg
      [a, b, c, d, e, f, g, w 0x435, w 0xf551e2ee] (by simp))

/--
info: 'WeightedValidator.zero_threshold_return' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms zero_threshold_return

/-- Both Boolean exits and the zero-threshold branch have inhabited frame predicates.
The frames here are constructed at their respective program counters. -/
theorem result_hypotheses (ok : Bool) (state : TransactionState) (substate : Substate) :
    ∃ (m : Message .shapella) (p gas : Nat) (zero branch : Evm .shapella Nat),
      128 ≤ p ∧ p < 2 ^ 64 ∧ 100 ≤ gas ∧
      Known (codeWith imm) m 0x29ae
        [0, 0, w 132, 0, 0, 0, w 0x223b, 0, 0, 0, 0, 0, 0, 0, w 0x435, w 0xf551e2ee]
        96 [(64, wordBytes (w p))] gas state substate .empty zero ∧
      Known (codeWith imm) m 0x223b
        [w (if ok then 1 else 0), 0, 0, 0, 0, 0, 0, 0, w 0x435, w 0xf551e2ee]
        96 [(64, wordBytes (w p))] gas state substate .empty branch := by
  generalize (codeWith imm) = code
  let m := { exampleMessage imm .shapella (messageCalldata 0 0 .empty) 10000 with code := code }
  let base : Evm .shapella Nat :=
    { (startFrame m state substate (GasMeter.start m.gas m.reservoir : Nat)) with
      code := code, validJumpDestinations := validJumpDestinations code }
  let mem := zeros 64 ++ wordBytes (w 128)
  let zero := { base with pc := 0x29ae, memory := mem, stack :=
    ⟨[0, 0, w 132, 0, 0, 0, w 0x223b, 0, 0, 0, 0, 0, 0, 0, w 0x435, w 0xf551e2ee], by decide⟩ }
  let branch := { base with pc := 0x223b, memory := mem, stack :=
    ⟨[w (if ok then 1 else 0), 0, 0, 0, 0, 0, 0, 0, w 0x435, w 0xf551e2ee], by change 10 ≤ STACK_LIMIT; decide⟩ }
  have holds : HoldsAll mem [(64, wordBytes (w 128))] := by
    intro fact hf
    obtain rfl := List.mem_singleton.mp hf
    exact ⟨by decide, by decide⟩
  have hsize : mem.size = 96 := by
    simp only [mem, ByteArray.size_append, size_zeros, size_wordBytes, Nat.reduceAdd]
  refine ⟨m, 128, 10000, zero, branch, by decide, by decide, by decide, ?_, ?_⟩ <;>
    exact ⟨⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩, hsize, rfl, holds⟩

/--
info: 'WeightedValidator.result_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms result_hypotheses

open EthLib.Execution.State.TransactionState (ReadsAs)

/-- At any gas, a zero threshold or empty signature gives refusal on an error-free run. -/
theorem message_refusal {fork : Fork} (hfork : .shapella ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {sender hash : Nat} {signature : ByteArray}
    (hcode : message.code = codeWith imm) (hdata : message.data = messageCalldata sender hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hsender : sender < 2 ^ 160) (hhash : hash < 2 ^ 256) (hsig : signature.size < 2 ^ 61)
    (hzero : (installed state message.currentTarget message.caller).threshold = 0 ∨ signature.size = 0)
    {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    ReadsAs stopped.state state ∧ stopped.output = messageWord false := by
  refine processMessage_of_safe (Q := fun e => ReadsAs e.state state ∧ e.output = messageWord false)
    hfork hvalue hprecompile ?_ hrun herr
  obtain ⟨frame, steps, body | failed⟩ :=
    message_entry hfork state substate hcode hdata hvalue hsender hhash hsig
  · refine Safe.of_reaches (steps.mono fun hs => .step hs) ?_
    refine Safe.of_any (bodyAny hfork hhash) ?_ body
    rintro e ⟨s, t, reads, hk⟩
    by_cases hz : w (installed state message.currentTarget message.caller).threshold = 0
    · rw [hz] at hk
      refine Safe.of_any (zero_threshold_return hfork (p := 384) (by decide) (by decide)
        _ _ _ _ _ _ _ _ _ _ _ _) ?_ hk
      rintro last ⟨stop, -, out, eq, -⟩
      exact Safe.of_stopped stop fun _ => ⟨eq.symm ▸ reads, out⟩
    · have hlen := hzero.resolve_left (fun h => hz (by rw [h]; rfl))
      rw [hlen] at hk
      refine Safe.of_any (enterParseAny hfork _ _ _ _ _ hz) ?_ hk
      intro parsed start
      refine Safe.of_any (emptyParse hfork _ _ _ _) ?_ start
      intro result done
      refine Safe.of_any (message_return (p := 416) (by decide) (by decide) false
        _ _ _ _ _ _ _) ?_ done
      rintro last ⟨stop, -, out, eq, -⟩
      exact Safe.of_stopped stop fun _ => ⟨eq.symm ▸ reads, out⟩
  · exact Safe.of_reaches (steps.mono fun hs => .step hs) (Safe.of_failed failed)

/-- An empty account and signature give an actual error-free refusal on Dencun. -/
theorem message_refusal_hypotheses :
    ∃ (m : Message .dencun) (s : TransactionState) (u : Substate) (sender hash : Nat)
        (sig : ByteArray) (e : Evm .dencun Nat),
      (.shapella : Fork) ≤ .dencun ∧ m.code = codeWith imm ∧ m.data = messageCalldata sender hash sig ∧
      m.value = 0 ∧ precompileAddress .dencun m = none ∧ sender < 2 ^ 160 ∧ hash < 2 ^ 256 ∧
      sig.size < 2 ^ 61 ∧ ((installed s m.currentTarget m.caller).threshold = 0 ∨ sig.size = 0) ∧
      (processMessage .dencun m s u).map Subtype.val = .ok e ∧ e.error = none ∧
      e.output = messageWord false ∧ ReadsAs e.state s ∧
      PrecompileReady m s (EthLib.Base.toAddressMasked 1) := by
  let m := exampleMessage imm .dencun (messageCalldata 0 0 .empty) 10000
  let s := TransactionState.ofBlock ⟨⟨∅, ∅, ∅⟩, ∅, ∅, ∅, ∅⟩
  have hz : (installed s m.currentTarget m.caller).threshold = 0 := by
    simp [installed, s, TransactionState.ofBlock, TransactionState.getStorage,
      State.State.getStorage, State.StorageMap.slot]
  obtain ⟨e, run, err, out, reads⟩ := zeroRun (imm := imm) (message := m) (substate := Substate.empty)
    (sender := 0) (hash := 0) (signature := .empty) (by decide) rfl rfl rfl rfl
    (Nat.two_pow_pos _) (Nat.two_pow_pos _) (Nat.two_pow_pos _) hz (by change 7613 ≤ 10000; decide)
  refine ⟨m, s, .empty, 0, 0, .empty, e, by decide, rfl, rfl, rfl, rfl,
    Nat.two_pow_pos _, Nat.two_pow_pos _, Nat.two_pow_pos _, .inl hz, run, err, out, reads, rfl, ?_⟩
  simp [s, TransactionState.ofBlock, TransactionState.getAccount,
    TransactionState.getAccountOptional, State.State.getAccountOptional, State.EMPTY_ACCOUNT]

/--
info: 'WeightedValidator.message_refusal' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms message_refusal

/--
info: 'WeightedValidator.message_refusal_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms message_refusal_hypotheses

/--
info: 'WeightedValidator.bodyAny' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms bodyAny

/--
info: 'WeightedValidator.approvalEnds' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms approvalEnds

/--
info: 'WeightedValidator.signerEntry' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms signerEntry

/--
info: 'WeightedValidator.keySigner' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms keySigner

/--
info: 'WeightedValidator.approvalRecovered' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms approvalRecovered

/--
info: 'WeightedValidator.approvalOrder' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms approvalOrder

/-- The runtime domain and WeightedMessage bytes give the specified digest. -/
theorem runtimeDigest_eq (self hash installHash : Nat) :
    (runtimeDigest self hash installHash).toNat = digest self hash installHash := rfl

def MessageResult {fork : Fork} (message : Message fork) (state : TransactionState)
    (hash : Nat) (signature : ByteArray) (stopped : Evm fork Nat) : Prop :=
  ReadsAs stopped.state state ∧
  (stopped.output = messageWord false ∨
    stopped.output = messageWord true ∧
      accepts (verifierAnswers message state) message.currentTarget.toU256.toNat hash
        (installed state message.currentTarget message.caller) signature)

/-- Every error-free isValidSignatureWithSender run preserves reads and returns
refusal or the success word for a signature satisfying accepts. -/
theorem message_sound {fork : Fork} (hfork : .dencun ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {sender hash : Nat} {signature : ByteArray}
    (hcode : message.code = codeWith imm) (hdata : message.data = messageCalldata sender hash signature)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hsender : sender < 2 ^ 160) (hhash : hash < 2 ^ 256) (hsig : signature.size < 2 ^ 61)
    (hrecover : PrecompileReady message state (toAddressMasked 1)) {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) : MessageResult message state hash signature stopped := by
  have hf : .shapella ≤ fork := Nat.le_trans (by decide : Fork.shapella ≤ .dencun) hfork
  by_cases hz : (installed state message.currentTarget message.caller).threshold = 0 ∨
      signature.size = 0
  · obtain ⟨reads, out⟩ := message_refusal hf hcode hdata hvalue hprecompile hsender hhash hsig
      hz hrun herr
    exact ⟨reads, .inl out⟩
  have hn : w (installed state message.currentTarget message.caller).threshold ≠ 0 := by
    intro he
    have ht : (installed state message.currentTarget message.caller).threshold < 2 ^ 256 :=
      Nat.lt_trans (Nat.mod_lt _ (Nat.two_pow_pos 24)) (by decide)
    have h := congrArg BitVec.toNat he
    rw [w_toNat ht] at h
    exact hz (.inl h)
  refine processMessage_of_safe (Q := MessageResult message state hash signature) hf hvalue hprecompile ?_ hrun herr
  obtain ⟨frame, steps, body | failed⟩ :=
    message_entry hf state substate hcode hdata hvalue hsender hhash hsig
  · refine Safe.of_reaches (steps.mono fun hs => .step hs) ?_
    refine Safe.of_any (bodyAny hf hhash) ?_ body
    rintro e ⟨s, t, reads, hk⟩
    refine Safe.of_any (enterParseAny hf _ _ _ _ _ hn) ?_ hk
    intro parse start
    refine Safe.of_any (approvalEnds hf hdata hsig (fun h => hz (.inr h)) _ _) ?_ start
    rintro after (refusal | ⟨xs, ends, offsets, parsed, positive, -, ready⟩)
    · refine Safe.of_any (message_return (p := 416) (by decide) (by decide) false
        _ _ _ _ _ _ _) ?_ refusal
      rintro last ⟨stop, -, out, eq, -⟩
      exact Safe.of_stopped stop fun _ => ⟨eq.symm ▸ reads, .inl out⟩
    refine verifyApprovals hf hrecover hdata hsig offsets positive reads
      (runtimeDigest message.currentTarget.toU256.toNat hash
        (installed state message.currentTarget message.caller).installHash)
      (Nat.pos_of_ne_zero fun h => hz (.inl h)) ?_ ready
    intro st ss output frame' q size ok same low high checked result
    refine Safe.of_any (message_return low high ok _ _ _ _ _ _ _) ?_ result
    rintro last ⟨stop, -, out, eq, -⟩
    refine Safe.of_stopped stop fun _ => ⟨eq.symm ▸ same, ?_⟩
    cases ok with
    | false => exact .inl out
    | true =>
      have valid := checked rfl
      rw [runtimeDigest_eq] at valid
      exact .inr ⟨out, accepts_of_checked parsed valid⟩
  · exact Safe.of_reaches (steps.mono fun hs => .step hs) (Safe.of_failed failed)

/-- The Dencun refusal run satisfies all the hypotheses of message_sound. -/
theorem message_sound_hypotheses :
    ∃ (m : Message .dencun) (s : TransactionState) (u : Substate) (sender hash : Nat)
        (sig : ByteArray) (e : Evm .dencun Nat),
      (.dencun : Fork) ≤ .dencun ∧ m.code = codeWith imm ∧ m.data = messageCalldata sender hash sig ∧
      m.value = 0 ∧ precompileAddress .dencun m = none ∧ sender < 2 ^ 160 ∧ hash < 2 ^ 256 ∧
      sig.size < 2 ^ 61 ∧ PrecompileReady m s (toAddressMasked 1) ∧
      (processMessage .dencun m s u).map Subtype.val = .ok e ∧ e.error = none ∧
      e.output = messageWord false ∧ ReadsAs e.state s := by
  obtain ⟨m, s, u, sender, hash, sig, e, -, code, data, value, pre, address, word, len, -,
    run, err, out, reads, ready⟩ := message_refusal_hypotheses (imm := imm)
  exact ⟨m, s, u, sender, hash, sig, e, by decide, code, data, value, pre, address, word, len,
    ready, run, err, out, reads⟩

/--
info: 'WeightedValidator.priorWeight' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms priorWeight

/--
info: 'WeightedValidator.lastWeight' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms lastWeight

/--
info: 'WeightedValidator.approvalLoop' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms approvalLoop

/--
info: 'WeightedValidator.verifyApprovals' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms verifyApprovals

/--
info: 'WeightedValidator.message_sound' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms message_sound

/--
info: 'WeightedValidator.message_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in #print axioms message_sound_hypotheses

/-- info: 'WeightedValidator.setThreshold_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setThreshold_sound

/-- info: 'WeightedValidator.setThreshold_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setThreshold_sound_hypotheses

/-- info: 'WeightedValidator.setWeight_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setWeight_sound

/-- info: 'WeightedValidator.setWeight_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setWeight_sound_hypotheses

/-- info: 'WeightedValidator.addOwner_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms addOwner_sound

/-- info: 'WeightedValidator.addOwner_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms addOwner_sound_hypotheses

/-- info: 'WeightedValidator.removeOwner_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms removeOwner_sound

/-- info: 'WeightedValidator.removeOwner_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms removeOwner_sound_hypotheses

/-- info: 'WeightedValidator.onUninstall_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms onUninstall_sound

/-- info: 'WeightedValidator.onUninstall_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms onUninstall_sound_hypotheses

/-- info: 'WeightedValidator.onInstall_initialized' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms onInstall_initialized

/-- info: 'WeightedValidator.onInstall_initialized_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms onInstall_initialized_hypotheses

/-- info: 'WeightedValidator.onInstall_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms onInstall_sound

/-- info: 'WeightedValidator.onInstall_sound_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms onInstall_sound_hypotheses

end WeightedValidator
