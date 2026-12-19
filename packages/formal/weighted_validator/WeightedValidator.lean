import WeightedValidator.Proofs.ApprovalOrder
import WeightedValidator.Proofs.KeyArguments
import WeightedValidator.Proofs.KeyReturn
import WeightedValidator.Proofs.ApprovalEnds
import WeightedValidator.Proofs.ApprovalSlice
import WeightedValidator.Proofs.WalletSigner
import WeightedValidator.Proofs.Message
import WeightedValidator.Proofs.Approvals
import WeightedValidator.CodeHash
import WeightedValidator.Proofs.Calldata
import WeightedValidator.Proofs.Entry
import WeightedValidator.Proofs.Return

namespace WeightedValidator

open EthLib.Base (Fork)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open BytecodeLogic

/-- At any gas, dispatch and ABI decoding either stop with an error or enter the body of
isValidSignatureWithSender with the supplied arguments and unchanged state and substate. -/
theorem message_entry {fork : Fork} (hfork : .shapella ≤ fork) {message : Message fork}
    (state : TransactionState) (substate : Substate) {sender hash : Nat} {signature : ByteArray}
    (hcode : message.code = CODE) (hdata : message.data = messageCalldata sender hash signature)
    (hvalue : message.value = 0) (hsender : sender < 2 ^ 160) (hhash : hash < 2 ^ 256)
    (hsig : signature.size < 2 ^ 61) :
    ∃ frame, Reaches (Step fork)
        (startFrame message state substate (GasMeter.start message.gas message.reservoir)) frame ∧
      (KnownAny CODE message 0x21a9
        [w signature.size, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
        96 [(64, wordBytes 128#256)] state substate .empty frame ∨ Failed frame) := by
  have words := messageWords sender hash signature hsender hhash hsig
  rw [← hdata] at words
  obtain ⟨sel, a, b, c, d, size⟩ := words
  have := padded_lt signature.size
  refine any_of (cost := 613) (message := message) (state := state) (substate := substate)
    (code := CODE) (pc := 0) (stack := []) (size := 0) (facts := []) (rd := .empty)
    (R := KnownAny CODE message 0x21a9
      [w signature.size, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
      96 [(64, wordBytes 128#256)] state substate .empty) (fun _ _ h => KnownAny.of_addGas h) ?_ _
    ⟨_, known_of_at_empty (at_startFrame hcode state substate)⟩
  intro gas hg
  exact Triple.consequence
    (decode hfork hvalue sel a b c d size hsender (le_padded _) (by omega) hg)
    (fun _ h => h) (fun _ h => ⟨_, h⟩)

/--
info: 'WeightedValidator.message_entry' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms message_entry

def exampleMessage (fork : Fork) (data : ByteArray) (gas : Nat) : Message fork where
  blockEnv :=
    { chainId := 1
      coinbase := 0
      number := 0
      gasLimit := 0
      timestamp := 0
      difficulty := 0
      blockHashes := []
      baseFeePerGas := fun _ => 0
      prevRandao := fun _ => 0
      excessBlobGas := fun _ => 0
      parentBeaconBlockRoot := fun _ => 0
      slotNumber := fun _ => 0 }
  txEnv :=
    { origin := 0
      gasPrice := 0
      blobVersionedHashes := fun _ => [] }
  caller := 0
  target := some 0
  currentTarget := 0
  gas := gas
  value := 0
  data := data
  codeAddress := none
  code := CODE
  depth := 0
  shouldTransferValue := true
  isStatic := false
  disablePrecompiles := false

/-- The entry hypotheses hold for a call with an empty signature. -/
theorem message_entry_hypotheses :
    ∃ (message : Message .shapella) (sender hash : Nat) (signature : ByteArray),
      (.shapella : Fork) ≤ .shapella ∧ message.code = CODE ∧
      message.data = messageCalldata sender hash signature ∧ message.value = 0 ∧
      sender < 2 ^ 160 ∧ hash < 2 ^ 256 ∧ signature.size < 2 ^ 61 := by
  exact ⟨exampleMessage .shapella (messageCalldata 0 0 .empty) 10000, 0, 0, .empty,
    by decide, rfl, rfl, rfl, Nat.two_pow_pos _, Nat.two_pow_pos _, Nat.two_pow_pos _⟩

/--
info: 'WeightedValidator.message_entry_hypotheses' depends on axioms: [propext, Quot.sound]
-/
#guard_msgs in
#print axioms message_entry_hypotheses

/--
info: 'WeightedValidator.zeroThreshold' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms zeroThreshold

/--
info: 'WeightedValidator.selectWord' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms selectWord

/--
info: 'WeightedValidator.accepts_of_checked' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms accepts_of_checked

/-- From the Boolean returned by _verifySorted, at any gas, the frame either fails or
returns its ERC-1271 word and keeps the state and substate. -/
theorem message_return {fork : Fork} {message : Message fork} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} {p size : Nat} (hp : 128 ≤ p) (hp' : p < 2 ^ 64)
    (ok : Bool) (a b c d e f g : EthLib.Base.U256) :
    Hoare fork (KnownAny CODE message 0x223b
      [w (if ok then 1 else 0), a, b, c, d, e, f, g, w 0x435, w 0xf551e2ee]
      size [(64, wordBytes (w p))] state substate rd)
      (fun evm => (evm.running = false ∧ evm.error = none ∧ evm.output = messageWord ok ∧
        evm.state = state ∧ evm.substate = substate) ∨ Failed evm) := by
  refine Hoare.any_seq (Q := KnownAny CODE message 0x435
    [w ((if ok then 0x1626ba7e else 0xffffffff) * 2 ^ 224), w 0xf551e2ee]
    size [(64, wordBytes (w p))] state substate rd) ?_ ?_
  · exact any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h)
      (fun _ hg => selectWord hg ok a b c d e f g)
  · exact any_of (cost := 200 + growth size (p + 32)) (fun _ _ h => h)
      (fun _ hg => encodeResult ok hp hp' hg)

/--
info: 'WeightedValidator.message_return' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms message_return

/-- A zero threshold reaches the refusal word or an error, for any signature and gas,
from the entry to _verifySorted. -/
theorem zero_threshold_return {fork : Fork} (hfork : .shapella ≤ fork)
    {message : Message fork} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {p size : Nat} (hp : 128 ≤ p) (hp' : p < 2 ^ 64)
    (len offset bound account cfg a b c d e f g : EthLib.Base.U256) :
    Hoare fork (KnownAny CODE message 0x29ae
      [0, len, offset, bound, account, cfg, w 0x223b, a, b, c, d, e, f, g, w 0x435, w 0xf551e2ee]
      size [(64, wordBytes (w p))] state substate rd)
      (fun evm => (evm.running = false ∧ evm.error = none ∧ evm.output = messageWord false ∧
        evm.state = state ∧ evm.substate = substate) ∨ Failed evm) := by
  refine Hoare.any_seq ?_ (message_return (message := message) (size := size) (rd := rd) hp hp' false a b c d e f g)
  exact any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h)
    (fun _ hg => zeroThreshold hfork hg len offset bound account cfg
      [a, b, c, d, e, f, g, w 0x435, w 0xf551e2ee] (by simp))

/--
info: 'WeightedValidator.zero_threshold_return' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms zero_threshold_return

/-- Both Boolean exits and the zero-threshold branch have inhabited frame predicates.
The frames here are constructed at their respective program counters. -/
theorem result_hypotheses (ok : Bool) (state : TransactionState) (substate : Substate) :
    ∃ (m : Message .shapella) (p gas : Nat) (zero branch : Evm .shapella Nat),
      128 ≤ p ∧ p < 2 ^ 64 ∧ 100 ≤ gas ∧
      Known CODE m 0x29ae
        [0, 0, w 132, 0, 0, 0, w 0x223b, 0, 0, 0, 0, 0, 0, 0, w 0x435, w 0xf551e2ee]
        96 [(64, wordBytes (w p))] gas state substate .empty zero ∧
      Known CODE m 0x223b
        [w (if ok then 1 else 0), 0, 0, 0, 0, 0, 0, 0, w 0x435, w 0xf551e2ee]
        96 [(64, wordBytes (w p))] gas state substate .empty branch := by
  generalize CODE = code
  let m := { exampleMessage .shapella (messageCalldata 0 0 .empty) 10000 with code := code }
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
#guard_msgs in
#print axioms result_hypotheses

open EthLib.Execution.State.TransactionState (ReadsAs)

/-- At any gas, a zero threshold or empty signature gives refusal on an error-free run. -/
theorem message_refusal {fork : Fork} (hfork : .shapella ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {sender hash : Nat} {signature : ByteArray}
    (hcode : message.code = CODE) (hdata : message.data = messageCalldata sender hash signature)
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
      (.shapella : Fork) ≤ .dencun ∧ m.code = CODE ∧ m.data = messageCalldata sender hash sig ∧
      m.value = 0 ∧ precompileAddress .dencun m = none ∧ sender < 2 ^ 160 ∧ hash < 2 ^ 256 ∧
      sig.size < 2 ^ 61 ∧ ((installed s m.currentTarget m.caller).threshold = 0 ∨ sig.size = 0) ∧
      (processMessage .dencun m s u).map Subtype.val = .ok e ∧ e.error = none ∧
      e.output = messageWord false ∧ ReadsAs e.state s ∧
      PrecompileReady m s (EthLib.Base.toAddressMasked 1) := by
  let m := exampleMessage .dencun (messageCalldata 0 0 .empty) 10000
  let s := TransactionState.ofBlock ⟨⟨∅, ∅, ∅⟩, ∅, ∅, ∅, ∅⟩
  have hz : (installed s m.currentTarget m.caller).threshold = 0 := by
    simp [installed, s, TransactionState.ofBlock, TransactionState.getStorage,
      State.State.getStorage, State.StorageMap.slot]
  obtain ⟨e, run, err, out, reads⟩ := zeroRun (message := m) (substate := Substate.empty)
    (sender := 0) (hash := 0) (signature := .empty) (by decide) rfl rfl rfl rfl
    (Nat.two_pow_pos _) (Nat.two_pow_pos _) (Nat.two_pow_pos _) hz (by change 7613 ≤ 10000; decide)
  refine ⟨m, s, .empty, 0, 0, .empty, e, by decide, rfl, rfl, rfl, rfl,
    Nat.two_pow_pos _, Nat.two_pow_pos _, Nat.two_pow_pos _, .inl hz, run, err, out, reads, rfl, ?_⟩
  simp [s, TransactionState.ofBlock, TransactionState.getAccount,
    TransactionState.getAccountOptional, State.State.getAccountOptional, State.EMPTY_ACCOUNT]

/--
info: 'WeightedValidator.message_refusal' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms message_refusal

/--
info: 'WeightedValidator.message_refusal_hypotheses' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms message_refusal_hypotheses

/--
info: 'WeightedValidator.bodyAny' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms bodyAny

/--
info: 'WeightedValidator.approvalEnds' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms approvalEnds

/--
info: 'WeightedValidator.signerEntry' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms signerEntry

/--
info: 'WeightedValidator.keySigner' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms keySigner

/--
info: 'WeightedValidator.approvalRecovered' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms approvalRecovered

/--
info: 'WeightedValidator.approvalOrder' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms approvalOrder

end WeightedValidator
