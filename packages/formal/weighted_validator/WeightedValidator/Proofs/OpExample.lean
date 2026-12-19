import WeightedValidator.Proofs.OpEntry
import WeightedValidator.Proofs.OpProposal
import WeightedValidator.Proofs.OpSignature
import WeightedValidator.Proofs.Operation
import WeightedValidator.Proofs.Return

namespace WeightedValidator
open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

section

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : TransactionState} {substate : Substate} {gas : Nat}

def exampleOp : PackedUserOperation :=
  ⟨toAddressMasked 0, w (2 ^ 254), .empty, .empty, 0, 0, 0, .empty, .empty⟩

private theorem exampleSize : (opCalldata exampleOp 0).size = 484 := by
  simp only [opCalldata, opTuple, ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
  decide

-- The replayable mode allocates two strings and computes the domain and typed hash.
set_option maxHeartbeats 1500000 in
private theorem exampleFinal (hf : .shapella ≤ fork) {x config : U256} (hg : 8000 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0x245b
      [1, x, w 0x1a8c, 0, 1, config, 0, 0, w 0, w 68, w 0x108, w 0x97003203]
      256 [(64, wordBytes 256#256)] gas state substate .empty)
      (fun e => ∃ g final, 7000 ≤ g ∧ Known (codeWith imm) message 0x1a8c
        [final, 0, 1, config, 0, 0, w 0, w 68, w 0x108, w 0x97003203]
        384 [(64, wordBytes 384#256)] g state substate .empty e) := by
  validator_until 6796
  refine Triple.of_imp fun _ h => ⟨_, _, by omega, h.mono ?_⟩
  intro fact hf
  obtain rfl := List.mem_singleton.mp hf
  exact List.mem_cons_of_mem _ (List.mem_cons_self ..)

-- The sender and the empty callData slice pass through both ABI helpers.
set_option maxHeartbeats 1600000 in
private theorem exampleCalls (hf : .shapella ≤ fork) {final config : U256} (hg : 7000 ≤ gas)
    (hd : message.data = opCalldata exampleOp 0) :
    HoareGA fork (Known (codeWith imm) message 0x1a8c
      [final, 0, 1, config, 0, 0, w 0, w 68, w 0x108, w 0x97003203]
      384 [(64, wordBytes 384#256)] gas state substate .empty)
      (fun e => ∃ g callHash, 5000 ≤ g ∧ Known (codeWith imm) message 0x1ae3
        [callHash, w 384, 0, 0, w PROPOSAL_TYPEHASH, 0, final, 1, config, 0, 0,
          w 0, w 68, w 0x108, w 0x97003203]
        416 [(64, wordBytes 384#256)] g state substate .empty e) := by
  have hs : message.data.size = 484 := by rw [hd, exampleSize]
  have sender : loadWord message.data 68 32 = 0 := by rw [hd, opSender]; rfl
  have calls := opCalls exampleOp 0 (by rw [exampleSize]; decide)
  rw [← hd] at calls
  obtain ⟨ho, hl, -⟩ := calls
  change beAt message.data 164 32 = 320 at ho
  change beAt message.data 388 32 = 0 at hl
  validator_until 6845
  rw [show (w 68).toNat = 68 by decide, sender]
  have off : loadWord message.data (add (w 68) 96#256).toNat 32 = w 320 := by
    rw [show (add (w 68) 96#256).toNat = 164 by decide, loadWord_eq, ho]
  have len : loadWord message.data (add (w 68) (w 320)).toNat 32 = 0 := by
    rw [show (add (w 68) (w 320)).toNat = 388 by decide, loadWord_eq, hl]; rfl
  repeat (first | validator_step | rw [off] | rw [len] | rw [hs])
  refine Triple.seq (calldatacopy_zeroGA (by validator_code) (by validator_code) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 6882
  intro e h
  have empty := h.read (start := 384) (bytes := wordBytes 0) (offset := 0) (length := 0)
    (by simp) (by decide)
  refine Triple.seq (keccak256_knownGA (by validator_code) (by validator_code)
    (by exact List.mem_cons_self ..) (by decide) (by change 30 ≤ _; omega)) ?_ e empty
  simp only [Nat.reduceAdd, show keccak256Cost 0#256 = 30 by decide]
  refine Triple.of_imp fun _ hk => ⟨_, _, by omega, hk.mono ?_⟩
  intro fact hf
  obtain rfl := List.mem_singleton.mp hf
  simp

-- Both proposal hashes have fixed memory locations for the empty callData example.
set_option maxHeartbeats 2300000 in
private theorem exampleProposal (hf : .shapella ≤ fork) {final config callHash : U256} (hg : 5000 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0x1ae3
      [callHash, w 384, 0, 0, w PROPOSAL_TYPEHASH, 0, final, 1, config, 0, 0,
        w 0, w 68, w 0x108, w 0x97003203]
      416 [(64, wordBytes 384#256)] gas state substate .empty)
      (fun e => ∃ g a b, 3000 ≤ g ∧ Known (codeWith imm) message 0x1b54
        [a, 0, b, final, 1, config, 0, 0, w 0, w 68, w 0x108, w 0x97003203]
        736 [(64, wordBytes 736#256)] g state substate .empty e) := by
  simp only [show w 384 = 384#256 by rfl]
  validator_until 6996
  refine Triple.of_imp fun _ h => ⟨_, _, _, by omega, h.mono ?_⟩
  intro fact hf
  obtain rfl := List.mem_singleton.mp hf
  exact List.mem_cons_of_mem _ (List.mem_cons_self ..)

-- The empty signature takes the direct call twice through the tuple signature decoder.
set_option maxHeartbeats 1800000 in
private theorem exampleExit (hf : .shapella ≤ fork) {a b final config : U256} (hg : 3000 ≤ gas)
    (hd : message.data = opCalldata exampleOp 0) :
    HoareGA fork (Known (codeWith imm) message 0x1b54
      [a, 0, b, final, 1, config, 0, 0, w 0, w 68, w 0x108, w 0x97003203]
      736 [(64, wordBytes 736#256)] gas state substate .empty)
      (fun e => e.running = false ∧ e.error = none ∧ e.output = opWord false ∧
        e.state = state ∧ e.substate = substate) := by
  have hs : message.data.size = 484 := by rw [hd, exampleSize]
  have sig := opSignature exampleOp 0 (by rw [exampleSize]; decide)
  rw [← hd] at sig
  obtain ⟨ho, hl, -⟩ := sig
  change beAt message.data 324 32 = 384 at ho
  change beAt message.data 452 32 = 0 at hl
  have off : loadWord message.data (add (w 68) 256#256).toNat 32 = w 384 := by
    rw [show (add (w 68) 256#256).toNat = 324 by decide, loadWord_eq, ho]
  have len : loadWord message.data (add (w 68) (w 384)).toNat 32 = 0 := by
    rw [show (add (w 68) (w 384)).toNat = 452 by decide, loadWord_eq, hl]; rfl
  repeat (first | validator_step | rw [off] | rw [len] | rw [hs])
  rw [show (w 264).toNat = 264 by decide]
  validator_until 282
  exact Triple.consequence (return_word (p := 736) (selector := w 0x97003203) (by decide))
    (fun _ h => h) fun _ h => ⟨h.1, h.2.1, h.2.2.1.trans (wordBytes_w (by decide)), h.2.2.2⟩

/-- A replayable operation with empty byte fields reaches the zero-threshold refusal. -/
theorem exampleOpRunAt (hf : .shapella ≤ fork) (hc : message.code = codeWith imm)
    (hd : message.data = opCalldata exampleOp 0) (hv : message.value = 0)
    (hp : precompileAddress fork message = none)
    (hz : (installed state message.currentTarget message.caller).threshold = 0)
    (hg : 15000 ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = opWord false ∧ ReadsAs stopped.state state := by
  have words := opWords exampleOp 0 (Nat.two_pow_pos _)
  rw [← hd] at words
  obtain ⟨sel, offset, arg, -⟩ := words
  have hs : message.data.size = 484 := by rw [hd, exampleSize]
  have run : HoareGA fork (Known (codeWith imm) message 0 [] 0 [] message.gas state substate .empty)
      (fun e => e.running = false ∧ e.error = none ∧ e.output = opWord false ∧
        ReadsAs e.state state) := by
    refine Triple.seq (decodeOp (tail := 128) hf sel offset arg hs (by decide) (by omega)) ?_
    refine Triple.seq (operationStorage (extra := 6200) hf (by omega)) ?_
    rintro e ⟨s, t, g, reads, enough, body⟩
    rw [hd, opMode, hz, show w (replayableMode exampleOp).toNat = 1 by decide] at body
    obtain ⟨a, sa, ga, final, ha, ka⟩ := exampleFinal hf (by omega) e body
    obtain ⟨b, sb, gb, calls, hb, kb⟩ := exampleCalls hf ha hd a ka
    obtain ⟨c, sc, gc, proposal, x, hc', kc⟩ := exampleProposal hf hb b kb
    obtain ⟨d, sd, stop, err, out, eq, -⟩ := exampleExit hf hc' hd c kc
    exact ⟨d, sa.trans (sb.trans (sc.trans sd)), stop, err, out, eq.symm ▸ reads⟩
  obtain ⟨e, hq, hr⟩ := processMessage_of_spec (state := state) (substate := substate)
    (Q := fun e => e.error = none ∧ e.output = opWord false ∧ ReadsAs e.state state)
    (HoareGA.toG run).toHoare (by simp [hv]) hp
    (by rw [startState_of_shapella hf]; exact known_of_at_empty (at_startFrame hc _ _))
  rw [rollbackOnError_of_error_eq_none hq.1] at hr
  exact ⟨e, hr, hq⟩

end

variable {imm : Immutables} {message : Message .dencun}
  {state : TransactionState} {substate : Substate}

/-- The zero-threshold example on Dencun. -/
theorem exampleOpRun (hc : message.code = codeWith imm)
    (hd : message.data = opCalldata exampleOp 0) (hv : message.value = 0)
    (hp : precompileAddress .dencun message = none)
    (hz : (installed state message.currentTarget message.caller).threshold = 0)
    (hg : 15000 ≤ message.gas) :
    ∃ stopped : Evm .dencun Nat,
      (processMessage .dencun message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧ stopped.output = opWord false ∧ ReadsAs stopped.state state :=
  exampleOpRunAt (by decide) hc hd hv hp hz hg

def exampleMessage (imm : Immutables) (fork : Fork) (data : ByteArray) (gas : Nat) : Message fork where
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
  code := codeWith imm
  depth := 0
  shouldTransferValue := true
  isStatic := false
  disablePrecompiles := false

/-- A Dencun call on an empty state satisfies all the hypotheses of op_sound. -/
theorem op_sound_hypotheses :
    ∃ (imm : Immutables) (m : Message .dencun) (s : TransactionState) (u : Substate)
        (op : PackedUserOperation) (hash : Nat) (e : Evm .dencun Nat),
      (.dencun : Fork) ≤ .dencun ∧ m.code = codeWith imm ∧ constructorValues m.currentTarget imm ∧
      m.data = opCalldata op hash ∧ m.value = 0 ∧ precompileAddress .dencun m = none ∧
      hash < 2 ^ 256 ∧ m.data.size < 2 ^ 61 ∧ PrecompileReady m s (toAddressMasked 1) ∧
      (processMessage .dencun m s u).map Subtype.val = .ok e ∧ e.error = none ∧
      e.output = opWord false ∧ ReadsAs e.state s := by
  let values : Immutables := ⟨0, 1, keccak "WeightedValidator".toUTF8, keccak "0.0.1".toUTF8,
    keccak (domainBytes 0 1)⟩
  let m := exampleMessage values .dencun (opCalldata exampleOp 0) 15000
  let s := TransactionState.ofBlock ⟨⟨∅, ∅, ∅⟩, ∅, ∅, ∅, ∅⟩
  have hz : (installed s m.currentTarget m.caller).threshold = 0 := by
    simp [installed, s, TransactionState.ofBlock, TransactionState.getStorage,
      State.State.getStorage, State.StorageMap.slot]
  obtain ⟨e, run, err, out, reads⟩ := exampleOpRun (imm := values) (message := m)
    (substate := Substate.empty) rfl rfl rfl rfl hz (Nat.le_refl _)
  refine ⟨values, m, s, .empty, exampleOp, 0, e, by decide, rfl, ⟨rfl, rfl, rfl, rfl⟩,
    rfl, rfl, rfl, Nat.two_pow_pos _, ?_, ⟨rfl, ?_⟩, run, err, out, reads⟩
  · change (opCalldata exampleOp 0).size < 2 ^ 61
    rw [exampleSize]; decide
  · simp [s, TransactionState.ofBlock, TransactionState.getAccount,
      TransactionState.getAccountOptional, State.State.getAccountOptional, State.EMPTY_ACCOUNT]

end WeightedValidator
