import WeightedValidator.Proofs.Operation

namespace WeightedValidator
open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {tail : List U256}
  {x : U256}

private theorem cacheChain {pc gas size : Nat} {facts : List (Nat × ByteArray)}
    (hf : .shapella ≤ fork) (hp : pc = 11291 ∨ pc = 11416)
    (hg : 2 ≤ gas) (ht : tail.length < 1024) :
    HoareGA fork (Known (codeWith imm) message pc tail size facts gas state substate .empty)
      (Known (codeWith imm) message (pc+1) (w message.blockEnv.chainId.toNat :: tail)
        size facts (gas-2) state substate .empty) := by
  have hi : .istanbul ≤ fork := Nat.le_trans (by decide) hf
  have hl : pc < (codeWith imm).size := by rw [runtimeSize, CODE_SIZE]; omega
  have hb : (codeWith imm)[pc] = 0x46 := by
    rw [fixedByte _ (by omega) (by omega) (by omega) (by omega) (by omega)]
    rcases hp with rfl | rfl <;> rfl
  exact Known.of_atGA fun _ => push_of_readFrameGA hl hb
    (ofByte_of_decode (op := .chainid) rfl hi) (instruction_chainid hi)
    (fun _ _ hm _ _ => by rw [hm]) hg ht

macro "cache_step" : tactic => `(tactic|
  evm_stepKGA [runtimeSize, fixedByte, fixedPush, runtimeDest, or_true, true_or,
    Nat.le_iff_lt_add_one, CODE, CODE_NAT, CODE_SIZE])

macro "cache_return" : tactic => `(tactic| repeat (fail_if_at_pc 6796; cache_step))

-- The two paths through _hashTypedData write different memory ranges.
set_option maxHeartbeats 1500000 in
theorem chainHash (hf : .shapella ≤ fork) (ht : tail.length ≤ 40)
    (hc : constructorValues message.currentTarget imm)
    (htag : (keccak "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)".toUTF8).toNat =
      0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f) :
    Hoare fork (KnownAny (codeWith imm) message 0x245b (0 :: x :: 0x1a8c#256 :: tail)
      256 [(64, wordBytes 256#256)] state substate .empty)
      (fun e => (∃ size, (size = 256 ∨ size = 416) ∧ KnownAny (codeWith imm) message 0x1a8c
        (w (hashForMode message.currentTarget.toU256.toNat message.blockEnv.chainId.toNat false x.toNat) :: tail)
        size [(64, wordBytes 256#256)] state substate .empty e) ∨ Failed e) := by
  refine any_of (cost := 1000) (by
    rintro k e ⟨size, hs, h⟩
    exact ⟨size, hs, KnownAny.of_addGas h⟩) ?_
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
  · cache_return
    rename_i hit
    refine Triple.of_imp fun e he => ?_
    have ptr := he.readFacts (start := 64) (length := 32) (bytes := wordBytes 256#256)
      (by evm_read; decide)
    rw [hpref, hc.2.2.2, ← hit, hw] at ptr
    simp only [wordBytes_toNat] at ptr
    simp only [hashForMode, Bool.false_eq_true, ite_false, ByteArray.append_assoc, w, BitVec.ofNat_toNat]
    refine ⟨256, .inl rfl, _, ptr.mono ?_⟩
    exact fun _ h => List.mem_cons.mpr (.inl (List.mem_singleton.mp h))
  · repeat cache_step
    refine Triple.seq (cacheChain hf (by decide) (by omega) (by simp; omega)) ?_
    evm_tidyK
    cache_return
    refine Triple.of_imp fun e he => ?_
    have ptr := he.readFacts (start := 64) (length := 32) (bytes := wordBytes 256#256)
      (by evm_read; decide)
    rw [hpref, name, ver] at ptr
    simp only [wordBytes_toNat, hc.2.1, hc.2.2.1, hw] at ptr
    simp only [domainBytes, htag, ByteArray.append_assoc, hashForMode, Bool.false_eq_true, ite_false,
      w, BitVec.ofNat_toNat]
    refine ⟨416, .inr rfl, _, ptr.mono ?_⟩
    exact fun _ h => List.mem_cons.mpr (.inl (List.mem_singleton.mp h))

end WeightedValidator
