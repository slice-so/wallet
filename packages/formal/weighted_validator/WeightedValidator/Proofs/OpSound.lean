import WeightedValidator.Proofs.OpEntry
import WeightedValidator.Proofs.OpDispatch
import WeightedValidator.Proofs.OpOperations
import WeightedValidator.Proofs.OpHashes

namespace WeightedValidator

open EthLib.Base (Address Fork U256 byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

section
variable {imm : Immutables}

/-- At any gas, dispatch and decoding either fail or enter validateUserOp with the
tuple at byte 68 and the supplied hash, preserving state and substate. -/
theorem op_entry {fork : Fork} (hfork : .shapella ≤ fork) {message : Message fork}
    (state : TransactionState) (substate : Substate) {op : PackedUserOperation} {hash : Nat}
    (hcode : message.code = codeWith imm) (hdata : message.data = opCalldata op hash)
    (hhash : hash < 2 ^ 256) (hsize : message.data.size < 2 ^ 61) :
    ∃ frame, Reaches (Step fork)
        (startFrame message state substate (GasMeter.start message.gas message.reservoir)) frame ∧
      (KnownAny (codeWith imm) message 0x19df [w hash, w 68, w 0x108, w 0x97003203]
        96 [(64, wordBytes 128#256)] state substate .empty frame ∨ Failed frame) := by
  have words := opWords op hash hhash
  rw [← hdata] at words
  obtain ⟨sel, offset, arg, size⟩ := words
  refine any_of (cost := 297) (message := message) (state := state) (substate := substate)
    (code := codeWith imm) (pc := 0) (stack := []) (size := 0) (facts := []) (rd := .empty)
    (R := KnownAny (codeWith imm) message 0x19df [w hash, w 68, w 0x108, w 0x97003203]
      96 [(64, wordBytes 128#256)] state substate .empty) (fun _ _ h => KnownAny.of_addGas h) ?_ _
    ⟨_, known_of_at_empty (at_startFrame hcode state substate)⟩
  intro gas hg
  exact Triple.consequence
    (decodeOp (tail := message.data.size - 356) hfork sel offset arg (by omega) (by omega) hg)
    (fun _ h => h) (fun _ h => ⟨_, h⟩)

end

/-- An error-free validateUserOp preserves reads and can return success only for acceptsOp. -/
theorem op_sound {fork : Fork} (hfork : .dencun ≤ fork) {message : Message fork}
    {state : TransactionState} {substate : Substate} {op : PackedUserOperation} {hash : Nat}
    {imm : Immutables} (hcode : message.code = codeWith imm)
    (hconstructor : constructorValues message.currentTarget imm) (hdata : message.data = opCalldata op hash)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hhash : hash < 2 ^ 256) (hsize : message.data.size < 2 ^ 61)
    (hrecover : PrecompileReady message state (toAddressMasked 1)) {stopped : Evm fork Nat}
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    ReadsAs stopped.state state ∧
      (stopped.output = opWord false ∨ stopped.output = opWord true ∧
        acceptsOp (verifierAnswers message state) state message.currentTarget message.caller
          message.blockEnv.chainId.toNat op hash) := by
  have hf : .shapella ≤ fork := Nat.le_trans (by decide : Fork.shapella ≤ .dencun) hfork
  let cfg := installed state message.currentTarget message.caller
  let self := message.currentTarget.toU256.toNat
  let chain := message.blockEnv.chainId.toNat
  let a := proposalHash self chain cfg.installHash op
  let b := finalHash self chain cfg.installHash op hash
  have ha : a < 2 ^ 256 := BitVec.isLt _
  have hb : b < 2 ^ 256 := BitVec.isLt _
  have hc : cfg.installHash < 2 ^ 256 := BitVec.isLt _
  have loc := opSignature op hash (hdata ▸ hsize)
  rw [← hdata] at loc
  obtain ⟨-, -, fit, eq⟩ := loc
  refine processMessage_of_safe (Q := fun e => ReadsAs e.state state ∧
    (e.output = opWord false ∨ e.output = opWord true ∧
      acceptsOp (verifierAnswers message state) state message.currentTarget message.caller
        chain op hash)) hf hvalue hprecompile ?_ hrun herr
  obtain ⟨frame, steps, body | failed⟩ := op_entry hf state substate hcode hdata hhash hsize
  case inr => exact Safe.of_reaches (steps.mono fun hs => .step hs) (Safe.of_failed failed)
  refine Safe.of_reaches (steps.mono fun hs => .step hs) ?_
  refine Safe.of_any (operationFinal hf hconstructor hdata hhash) ?_ body
  rintro after ⟨s, t, size, reads, sizes, final⟩
  have lower : (if replayableMode op then 384 else 256) ≤ size := by omega
  have upper : size ≤ 416 := by
    cases h : replayableMode op <;> simp [h] at sizes <;> omega
  refine Safe.of_any (operationProposal hf hconstructor hdata hsize lower upper) ?_ final
  rintro before ⟨sz, inside, high, hashes⟩
  rw [w_toNat hc] at hashes
  refine Safe.of_any (operationDispatch hf hdata hsize) ?_ hashes
  intro verifier args
  have bounds : 128 ≤ (if replayableMode op then 736 else 480) ∧
      (if replayableMode op then 736 else 480) ≤ 736 := by split <;> decide
  by_cases batch : byteAtOrZero op.signature 0 = 0xff
  case' pos =>
    simp only [batch, decide_true, ite_true] at args
    refine opVerifyOperations hf hrecover fit eq hsize bounds.1 bounds.2 inside high
      (by simp) reads ?_ args
  case' neg =>
    simp only [decide_eq_true_eq, ite_eq_right batch] at args
    refine opVerifyUserOp hf hrecover (by validator_dest) fit eq hsize bounds.1
      (by omega) high (by simp) reads ?_ args
  all_goals
    intro st ss output result q n ok same low large checked returned
    first
    | refine Safe.of_any (operationReturn hf low large true ok _ _ _ _ _ _ _ _ _) ?_ returned
    | refine Safe.of_any (operationReturn hf low large false ok _ _ _ _ _ _ _ _ _) ?_ returned
    rintro last ⟨stop, -, out, sameState, -⟩
    refine Safe.of_stopped stop fun _ => ⟨sameState.symm ▸ same, ?_⟩
    cases ok with
    | false => exact .inl out
    | true =>
      have valid := checked rfl
      rw [w_toNat ha, w_toNat hb] at valid
      exact .inr ⟨out, by simpa only [acceptsOp, batch, ite_false, ite_true] using valid⟩

end WeightedValidator
