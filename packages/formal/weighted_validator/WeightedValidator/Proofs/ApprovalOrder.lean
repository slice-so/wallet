import WeightedValidator.Proofs.ApprovalRecovered

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size len count : Nat} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {tail : List U256}
  {value prev old total threshold digest account : U256}

-- Each comparison includes its own unwind to the Boolean return on refusal.
set_option maxHeartbeats 320000 in
/-- Both comparisons in _verifySorted use only the low 160 bits of each signer. -/
theorem approvalOrder (hf : .shapella ≤ fork) (ht : tail.length ≤ 30) (index : Option U256) :
    let locals := verifyLocals len count prev old total threshold digest account (0x223b#256 :: tail)
    let updated := verifyLocals len count prev value total threshold digest account (0x223b#256 :: tail)
    let before := match index with
      | some i => KnownAny (codeWith imm) message 0x2a08 (value :: i :: locals) size facts state substate rd
      | none => KnownAny (codeWith imm) message 0x2aee (value :: locals) size facts state substate rd
    let after := match index with
      | some i => KnownAny (codeWith imm) message 0x2a4b (i :: updated) size facts state substate rd
      | none => KnownAny (codeWith imm) message 0x2b30 updated size facts state substate rd
    Hoare fork before (fun e => (if prev.toNat % 2 ^ 160 < value.toNat % 2 ^ 160 then after
      else KnownAny (codeWith imm) message 0x223b (0 :: tail) size facts state substate rd) e ∨ Failed e) := by
  dsimp only [verifyLocals]
  cases index <;> dsimp only <;>
    refine any_of (cost := 200) (by
      intro k e h
      split at h <;> simp only [*, ite_true, ite_false] <;> exact KnownAny.of_addGas h) ?_ <;>
    intro gas hg
  · parse_until 11039
    rw [slotMask value (n := 160) (by decide), slotMask prev (n := 160) (by decide)]
    parse_until 11040
    rw [greaterThan_w (by omega) (by omega)]
    split
    · parse_until 11056
      exact Triple.of_imp fun _ h => ⟨_, h⟩
    · parse_until 8763
      exact Triple.of_imp fun _ h => ⟨_, h⟩
  · parse_until 10809
    rw [slotMask value (n := 160) (by decide), slotMask prev (n := 160) (by decide)]
    parse_until 10810
    rw [greaterThan_w (by omega) (by omega)]
    split
    · parse_until 10827
      exact Triple.of_imp fun _ h => ⟨_, h⟩
    · parse_until 8763
      exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
