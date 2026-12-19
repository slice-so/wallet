import WeightedValidator.Proofs.OpProposalReplay

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {tail : List U256}
  {x : U256}

macro "proposal_cache_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | cache_step | proposal_in))

macro "proposal_cache_grow " n:num : tactic => `(tactic| (
  refine mstore_bGA (p := $n) (B := 2 ^ 62) (by decide) (by validator_code)
    (by evm_code [runtimeSize, fixedByte, or_true, true_or, Nat.le_iff_lt_add_one, CODE, CODE_NAT, CODE_SIZE])
    (by omega) (by decide) (by decide) (by omega) ?_
  rintro _ _ ⟨_, _, _, _, _, _, _, _⟩
  evm_tidyK))

-- The two paths through _hashTypedData write different memory ranges.
set_option maxHeartbeats 1500000 in
theorem proposalChain {sz : Nat} (hsz : 480 ≤ sz) (hu : sz ≤ 2 ^ 62)
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 40)
    (hc : constructorValues message.currentTarget imm) :
    Hoare fork (KnownAny (codeWith imm) message 0x245b (0 :: x :: 0x1b54#256 :: tail)
      sz [(64, wordBytes 480#256)] state substate .empty)
      (fun e => (∃ size, 480 ≤ size ∧ size ≤ 2 ^ 62 ∧ KnownAny (codeWith imm) message 0x1b54
        (w (hashForMode message.currentTarget.toU256.toNat message.blockEnv.chainId.toNat false x.toNat) :: tail)
        size [(64, wordBytes 480#256)] state substate .empty e) ∨ Failed e) := by
  refine any_of (cost := 1200 + memoryGasCost (2 ^ 62)) (by
    rintro k e ⟨size, hs, hh, h⟩
    exact ⟨size, hs, hh, KnownAny.of_addGas h⟩) ?_
  intro gas hg
  obtain ⟨sep, addr, chain, name, ver⟩ := cacheWords imm
  repeat validator_step
  rw [sep]
  repeat evm_stepKGA [runtimeSize, fixedByte, fixedPush, sep, addr, chain, name, ver,
    runtimeDest, or_true, true_or, Nat.le_iff_lt_add_one, CODE, CODE_NAT, CODE_SIZE]
  refine Triple.seq (cacheChain hf (by decide) (by omega) (by simp; omega)) ?_
  evm_tidyK
  repeat cache_step
  rw [hc.1, equal, equal, ite_eq_left rfl]
  have hw : (w message.blockEnv.chainId.toNat).toNat = message.blockEnv.chainId.toNat :=
    w_toNat (Nat.lt_trans message.blockEnv.chainId.toNat_lt (by decide))
  have hpref : memoryReadBytes (memoryReadBytes (wordBytes 1801721325924909056#256) 0 26) 24 2 =
      beBytes 2 0x1901 := by decide
  split
  · proposal_cache_until 6996
    rename_i hit
    refine Triple.of_imp fun e he => ?_
    have ptr := he.readFacts (start := 64) (length := 32) (bytes := wordBytes 480#256)
      (by evm_read; decide)
    rw [hpref, hc.2.2.2, ← hit, hw] at ptr
    simp only [wordBytes_toNat] at ptr
    simp only [hashForMode, Bool.false_eq_true, ite_false, ByteArray.append_assoc, w, BitVec.ofNat_toNat]
    refine ⟨sz, hsz, hu, _, ptr.mono ?_⟩
    exact fun _ h => List.mem_cons.mpr (.inl (List.mem_singleton.mp h))
  · proposal_cache_until 11337
    proposal_cache_grow 480
    proposal_cache_until 11375
    proposal_cache_grow 512
    proposal_cache_until 11415
    proposal_grow 544
    refine Triple.seq (cacheChain hf (by decide) (by omega) (by simp; omega)) ?_
    evm_tidyK
    proposal_cache_until 11421
    proposal_grow 576
    proposal_cache_until 11427
    proposal_grow 608
    proposal_cache_until 6996
    refine Triple.of_imp fun e he => ?_
    have ptr := he.readFacts (start := 64) (length := 32) (bytes := wordBytes 480#256)
      (by evm_read; decide)
    rw [hpref, name, ver] at ptr
    simp only [wordBytes_toNat, hc.2.1, hc.2.2.1, hw] at ptr
    simp only [domainBytes, CHAIN_DOMAIN_TYPEHASH, ByteArray.append_assoc, hashForMode, Bool.false_eq_true, ite_false,
      w, BitVec.ofNat_toNat]
    refine ⟨_, by omega, by omega, _, ptr.mono ?_⟩
    exact fun _ h => List.mem_cons.mpr (.inl (List.mem_singleton.mp h))

end WeightedValidator
