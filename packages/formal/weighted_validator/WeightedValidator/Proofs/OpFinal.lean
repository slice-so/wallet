import WeightedValidator.Proofs.OpChain
import WeightedValidator.Proofs.OpReplay
import WeightedValidator.Proofs.OpMode

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- At any gas validateUserOp fails or returns from its first _hashForMode with finalHash. -/
theorem operationFinal {imm : Immutables} {fork : Fork} {message : Message fork}
    {state : State.TransactionState} {substate : Substate} {op : PackedUserOperation} {hash : Nat}
    (hf : .shapella ≤ fork) (hc : constructorValues message.currentTarget imm)
    (hd : message.data = opCalldata op hash) (hh : hash < 2 ^ 256)
    (hdomain : (keccak "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)".toUTF8).toNat =
      0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f)
    (htag : (keccak "WeightedUserOperation(bytes32 userOpHash,bytes32 installHash)".toUTF8).toNat =
      0x1945e9a5838b773217a68a6c564be1067189076c7dafa505dd5ba0fe2baf3968) :
    Hoare fork (KnownAny (codeWith imm) message 0x19df [w hash, w 68, w 0x108, w 0x97003203]
      96 [(64, wordBytes 128#256)] state substate .empty)
      (fun e =>
        let cfg := installed state message.currentTarget message.caller
        let final := finalHash message.currentTarget.toU256.toNat message.blockEnv.chainId.toNat
          cfg.installHash op hash
        let p := if replayableMode op then 384 else 256
        (∃ s t size, ReadsAs s state ∧ (size = p ∨ (p = 256 ∧ size = 416)) ∧
          KnownAny (codeWith imm) message 0x1a8c
            [w final, 0, w (replayableMode op).toNat, w cfg.installHash, w cfg.threshold, 0,
              w hash, w 68, w 0x108, w 0x97003203]
            size [(64, wordBytes (w p))] s t .empty e) ∨ Failed e) := by
  rintro e ⟨g, h⟩
  obtain ⟨mid, hr, ⟨k, s, t, gas, hs, -, hk⟩ | failed⟩ :=
    HoareGA.low (operationStorage hf (gas := g + 7000) (by omega)) e ⟨7000, Known.addGas h⟩
  case inr => exact ⟨mid, hr, .inr failed⟩
  have hk := (Known.of_addGas hk).2
  rw [hd, opMode] at hk
  have hi : (installed state message.currentTarget message.caller).installHash < 2 ^ 256 :=
    BitVec.isLt _
  simp only [wordBytes_toNat, w_toNat hh, w_toNat hi] at hk
  simp only [finalHash, htag, ByteArray.append_assoc]
  cases hm : replayableMode op <;> rw [hm] at hk
  · obtain ⟨z, hz, ⟨size, hsize, out⟩ | fail⟩ :=
      chainHash hf (by simp) hc hdomain mid ⟨_, hk⟩
    case inr => exact ⟨z, hr.trans hz, .inr fail⟩
    exact ⟨z, hr.trans hz, .inl ⟨s, t, size, hs, hsize.imp_right (fun h => ⟨rfl, h⟩), out⟩⟩
  · obtain ⟨z, hz, out | fail⟩ := replayHash hf (by simp) mid ⟨_, hk⟩
    case inr => exact ⟨z, hr.trans hz, .inr fail⟩
    exact ⟨z, hr.trans hz, .inl ⟨s, t, 384, hs, .inl rfl, out⟩⟩

end WeightedValidator
