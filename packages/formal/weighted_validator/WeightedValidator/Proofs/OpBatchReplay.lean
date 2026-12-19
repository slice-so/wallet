import WeightedValidator.Proofs.OpProposalReplay

namespace WeightedValidator
open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos off next p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf node root offset ret sibling digest : U256}

private def domainName := 0x576569676874656456616c696461746f72000000000000000000000000000000#256
private def domainVersion := 0x302e302e31000000000000000000000000000000000000000000000000000000#256

-- Four writes expand memory relative to the pointer left by both Merkle proofs.
set_option maxHeartbeats 1200000 in
private theorem batchStrings (hf : .shapella ≤ fork) (ht : tail.length ≤ 40)
    (hp : 128 ≤ p) (hi : p ≤ size) (hb : p < 2 ^ 60) (hu : size ≤ 2 ^ 62) :
    Hoare fork (KnownAny (codeWith imm) message 0x28d4 tail size [(64, wordBytes (w p))]
      state substate rd)
      (fun e => (∃ sz, p + 128 ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        KnownAny (codeWith imm) message 0x2945
          (w (p + 64) :: w p :: 0 :: 0 :: 0 :: tail) sz
          [(p + 96, wordBytes domainVersion), (p + 64, wordBytes 5),
           (64, wordBytes (w (p + 128))), (p + 32, wordBytes domainName), (p, wordBytes 17)]
          state substate rd e) ∨ Failed e) := by
  refine any_of (cost := 350 + memoryGasCost (2 ^ 62)) (by
    rintro k e ⟨sz, hl, hh, h⟩
    exact ⟨sz, hl, hh, KnownAny.of_addGas h⟩) ?_
  intro gas hg
  validator_until 10467
  rw [show add 64#256 (w p) = w (p + 64) by rw [← Nat.add_comm 64 p]; exact add_w 64 p]
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by change 96 ≤ size; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  ekeep
  validator_until 10471
  proposal_store
  validator_until 10513
  rw [show add (w p) 32#256 = w (p + 32) from add_w p 32]
  proposal_store
  validator_until 10521
  rw [show add 64#256 (w (p + 64)) = w (p + 128) by
    rw [show p + 128 = 64 + (p + 64) by omega]; exact add_w 64 _]
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by change 96 ≤ _; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  ekeep
  validator_until 10525
  proposal_store
  validator_until 10562
  rw [show add (w (p + 64)) 32#256 = w (p + 96) by
    rw [show p + 96 = p + 64 + 32 by omega]; exact add_w _ 32]
  proposal_store
  validator_until 10565
  exact Triple.of_imp fun _ h => ⟨_, by omega, by omega, _, h⟩

-- The domain hashes two short strings at variable addresses, then reuses scratch memory.
set_option maxHeartbeats 1700000 in
theorem opBatchReplay (hf : .shapella ≤ fork) (ht : tail.length ≤ 38)
    (hp : 128 ≤ p) (hi : p ≤ size) (hb : p < 2 ^ 60) (hu : size ≤ 2 ^ 62)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    Hoare fork (KnownAny (codeWith imm) message 0x28d4 (digest :: ret :: tail)
      size [(64, wordBytes (w p))] state substate rd)
      (fun e => (∃ sz, p + 128 ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        KnownAny (codeWith imm) message ret.toNat
          (w (hashForMode message.currentTarget.toU256.toNat 0 true digest.toNat) :: tail)
          sz [(64, wordBytes (w (p + 128)))] state substate rd e) ∨ Failed e) := by
  refine Hoare.any_seq (batchStrings hf (by simp; omega) hp hi hb hu) ?_
  rintro frame ⟨sz, low, high, entry⟩
  refine any_of (cost := 700) (by
    rintro k e ⟨t, hl, hh, h⟩
    exact ⟨t, hl, hh, KnownAny.of_addGas h⟩) ?_ frame entry
  intro gas hg
  validator_until 10607
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by change 32 ≤ sz; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  ekeep
  validator_until 10609
  refine Triple.seq (mload_wGA (word := 17#256) (by omega) (by validator_code)
    (by validator_code) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 10614
  rw [show add (w p) 32#256 = w (p + 32) from add_w p 32]
  intro e h
  have name := h.read (start := p + 32) (bytes := wordBytes domainName)
    (offset := 0) (length := 17) (by simp) (by simp [size_wordBytes])
  rw [Nat.add_zero, show memoryReadBytes (wordBytes domainName) 0 17 =
    "WeightedValidator".toUTF8 by decide] at name
  refine Triple.seq (keccak256_knownGA (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
    (by decide) (by change 36 ≤ _; omega)) ?_ e name
  simp only [Nat.reduceAdd, show keccak256Cost 17#256 = 36 by decide]
  validator_until 10617
  refine Triple.seq (mstore_inGA (by validator_code) (by validator_code)
    (by change 64 ≤ sz; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  ekeep
  validator_until 10619
  refine Triple.seq (mload_wGA (word := 5#256) (by omega) (by validator_code)
    (by validator_code) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  validator_until 10624
  rw [show add (w (p + 64)) 32#256 = w (p + 96) by
    rw [show p + 96 = p + 64 + 32 by omega]; exact add_w _ 32]
  intro e' h'
  have version := h'.read (start := p + 96) (bytes := wordBytes domainVersion)
    (offset := 0) (length := 5) (by simp) (by simp [size_wordBytes])
  rw [Nat.add_zero, show memoryReadBytes (wordBytes domainVersion) 0 5 =
    "0.0.1".toUTF8 by decide] at version
  refine Triple.seq (keccak256_knownGA (by validator_code) (by validator_code)
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
    (by decide) (by change 36 ≤ _; omega)) ?_ e' version
  simp only [Nat.reduceAdd, show keccak256Cost 5#256 = 36 by decide]
  intro frame2 h2
  have reduced := h2.mono (fewer := [(32, wordBytes (keccak "WeightedValidator".toUTF8)),
    (0, wordBytes (w DOMAIN_TYPEHASH)), (64, wordBytes (w (p + 128)))]) (by
      intro q hq
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl | rfl <;> simp [DOMAIN_TYPEHASH, w])
  revert reduced
  clear h2
  generalize frame2 = z
  revert z
  proposal_until 10669
  refine Triple.seq (Known.of_atGA fun _ => jumpGA
    (by validator_code) (by validator_code) (by evm_gas) hj) ?_
  refine Triple.of_imp fun _ he => ?_
  rw [show memoryReadBytes (wordBytes 6401#256) 30 2 = beBytes 2 0x1901 by decide] at he
  simp only [wordBytes_toNat] at he
  simp only [hashForMode, ite_true, ByteArray.append_assoc, w, BitVec.ofNat_toNat]
  refine ⟨sz, low, high, _, he.mono ?_⟩
  intro fact hfact
  obtain rfl := List.mem_singleton.mp hfact
  exact List.mem_cons_of_mem _ (List.mem_cons_self ..)

end WeightedValidator
