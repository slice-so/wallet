import WeightedValidator.Proofs.Body
import WeightedValidator.Spec
import BytecodeLogic.Top

namespace WeightedValidator

open EthLib.Base (Address Fork U256 byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

-- Both storage reads, the mode bit and the struct hash normalize in one segment.
set_option maxHeartbeats 1200000 in
theorem operationStorage {imm : Immutables} {fork : Fork} {message : Message fork}
    {state : State.TransactionState} {substate : Substate}
    (hfork : .shapella ≤ fork) {gas hash : Nat} (hg : 7000 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0x19df [w hash, w 68, w 0x108, w 0x97003203]
      96 [(64, wordBytes 128#256)] gas state substate .empty)
      (fun e =>
        let cfg := installed state message.currentTarget message.caller
        let config := w cfg.installHash
        let tag := 0x1945e9a5838b773217a68a6c564be1067189076c7dafa505dd5ba0fe2baf3968#256
        let digest := keccak (wordBytes tag ++ (wordBytes (w hash) ++ wordBytes config))
        let mode := isZero (isZero (bitwiseAnd (loadWord message.data 100 32) (w (2 ^ 254))))
        ∃ s t g, ReadsAs s state ∧ 1800 ≤ g ∧
          Known (codeWith imm) message 0x245b
            [mode, digest, w 0x1a8c, 0, mode, config, w cfg.threshold, 0, w hash, w 68,
              w 0x108, w 0x97003203] 256 [(64, wordBytes 256#256)] g s t .empty e) := by
  repeat validator_step
  refine slotReadThen (cost := 4500) (Nat.le_trans (by decide) hfork)
    (by validator_code) (by validator_code) (by omega) ?_
  intro g h
  simp only [Nat.reduceAdd]
  repeat validator_step
  refine slotReadThen (cost := 2200) (Nat.le_trans (by decide) hfork)
    (by validator_code) (by validator_code) (by omega) ?_
  intro g' h'
  simp only [Nat.reduceAdd]
  validator_until 9307
  refine Triple.of_imp fun e he => ?_
  rw [slotMask _ (n := 24) (by decide), div, ite_eq_right (by decide),
    BitVec.toNat_ofNat, Nat.mod_mod_of_dvd _ (show 2 ^ 24 ∣ 2 ^ 256 from
      Nat.pow_dvd_pow _ (by decide))] at he
  simp only [wordBytes_toNat] at he
  dsimp only [installed]
  have wordRound (x : U256) : w x.toNat = x := by simp [w]
  simp only [wordRound, wordBytes_toNat]
  refine ⟨_, _, g' - 268, ((ReadsAs.refl state).recordStorageRead _ _).recordStorageRead _ _, by omega,
    he.mono ?_⟩
  intro fact hf
  obtain rfl := List.mem_singleton.mp hf
  exact List.mem_cons_self ..

private theorem readImmediate {imm : Immutables} {pc : Nat} {x : U256}
    (fit : pc + 32 < CODE_SIZE)
    (bytes : ∀ i, ∀ h : i < (codeWith imm).size, pc < i → i ≤ pc + 32 →
      (codeWith imm)[i] = NatCode.natByte x.toNat 32 (i - (pc + 1))) :
    pushData (codeWith imm) pc 32 = x := by
  trans pushData (NatCode.ofNat x.toNat 33) 0 32
  · unfold pushData
    rw [bufferRead_eq, bufferRead_eq]
    apply congrArg (BitVec.ofNat 256)
    apply congrArg EthLib.Base.ByteOrder.ofBE
    refine List.map_congr_left fun j hj => ?_
    have hj := List.mem_range.mp hj
    rw [NatCode.byteAtOrZero_ofNat]
    unfold byteAtOrZero
    rw [dite_eq_left (show pc + 1 + j < (codeWith imm).size by rw [runtimeSize]; omega)]
    rw [bytes _ _ (by omega) (by omega), Nat.add_sub_cancel_left]
    simp [NatCode.natByte, show 0 + 1 + j < 33 by omega, hj,
      show 33 - 1 - (1 + j) = 32 - 1 - j by omega]
  · rw [NatCode.pushData_ofNat _ _ _ _ (by decide)]
    change BitVec.ofNat 256 (x.toNat >>> 0 % 2 ^ 256) = x
    simp [Nat.mod_eq_of_lt x.isLt]

/-- The five PUSH32 instructions in _hashTypedData read exactly the supplied words. -/
theorem cacheWords (imm : Immutables) :
    pushData (codeWith imm) 11190 32 = imm.cachedDomainSeparator ∧
    pushData (codeWith imm) 11223 32 = imm.cachedThis ∧
    pushData (codeWith imm) 11258 32 = imm.cachedChainId ∧
    pushData (codeWith imm) 11338 32 = imm.cachedNameHash ∧
    pushData (codeWith imm) 11376 32 = imm.cachedVersionHash := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩ <;>
    refine readImmediate (by decide) ?_ <;>
    intro i hi lo up <;>
    simp only [codeWith, ByteArray.getElem_eq_getElem_data, Array.getElem_ofFn, patchWord,
      cachedDomainSeparatorOffset, cachedThisOffset, cachedChainIdOffset, cachedNameHashOffset,
      cachedVersionHashOffset, Nat.reduceAdd]
  · simp only [show (11191 ≤ i ∧ i < 11223) by omega, true_and, ↓reduceIte]
  · simp only [show ¬ (11191 ≤ i ∧ i < 11223) by omega,
      show (11224 ≤ i ∧ i < 11256) by omega, true_and, ↓reduceIte]
  · simp only [show ¬ (11191 ≤ i ∧ i < 11223) by omega,
      show ¬ (11224 ≤ i ∧ i < 11256) by omega,
      show (11259 ≤ i ∧ i < 11291) by omega, true_and, ↓reduceIte]
  · simp only [show ¬ (11191 ≤ i ∧ i < 11223) by omega,
      show ¬ (11224 ≤ i ∧ i < 11256) by omega,
      show ¬ (11259 ≤ i ∧ i < 11291) by omega,
      show (11339 ≤ i ∧ i < 11371) by omega, true_and, ↓reduceIte]
  · simp only [show ¬ (11191 ≤ i ∧ i < 11223) by omega,
      show ¬ (11224 ≤ i ∧ i < 11256) by omega,
      show ¬ (11259 ≤ i ∧ i < 11291) by omega,
      show ¬ (11339 ≤ i ∧ i < 11371) by omega,
      show (11377 ≤ i ∧ i < 11409) by omega, true_and, ↓reduceIte]

/-- The cache hit and _buildDomainSeparator agree on the current chain's domain.
The second branch uses the two hashes read from the immutable operands. -/
theorem operationDomain {self : Address} {imm : Immutables}
    (hc : constructorValues self imm) (chain : U256) :
    (if chain = imm.cachedChainId ∧ self.toU256 = imm.cachedThis then imm.cachedDomainSeparator
     else keccak (word (keccak
       "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)".toUTF8).toNat ++
       word imm.cachedNameHash.toNat ++ word imm.cachedVersionHash.toNat ++ word chain.toNat ++
       word self.toU256.toNat)) = keccak (domainBytes self.toU256.toNat chain.toNat) := by
  split
  · next hit => rw [hit.1, hc.2.2.2]
  · rw [hc.2.1, hc.2.2.1]
    rfl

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
  sorry

end WeightedValidator
