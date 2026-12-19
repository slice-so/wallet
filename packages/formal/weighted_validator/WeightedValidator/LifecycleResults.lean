import WeightedValidator.Edits
import WeightedValidator.Proofs.Uninstall
import WeightedValidator.Proofs.Occupied

namespace WeightedValidator

open EthLib.Base (Fork Address U256)
open EthLib.Execution EthLib.Execution.Evm
open EthLib.Execution.State (TransactionState)
open BytecodeLogic Config

variable {imm : Immutables} {fork : Fork} {m : Message fork} {s : TransactionState}
  {b : ByteArray} {ids : List Nat}

theorem onUninstall_sound (u : Substate) (hf : .shapella ≤ fork)
    (hc : m.code = codeWith imm) (hd : m.data = uninstallData b)
    (hv : m.value = 0) (hp : precompileAddress fork m = none)
    (can : CanStore m s) (hb : b.size < 2 ^ 61)
    (path : Linked s m.currentTarget m.caller ids) :
    Decides m s u (380000 + 130000 * ids.length) True
      (fun z => uninstalls s z m.currentTarget m.caller ids) :=
  decidesOfRun hf hc hv hp (fun _ hg => uninstallRun hf can hb hd path hg)

/-- The first install guard precedes decoding the inner payload and every write. -/
theorem onInstall_initialized (u : Substate) (hf : .shapella ≤ fork)
    (hc : m.code = codeWith imm) (hd : m.data = installData b)
    (hv : m.value = 0) (hp : precompileAddress fork m = none)
    (hb : b.size < 2 ^ 61) (live : total (read s m.currentTarget (slot m.caller 0)) ≠ 0) :
    (∀ e : Evm fork Nat, (processMessage fork m s u).map Subtype.val = .ok e → e.error ≠ none) ∧
    (5000 ≤ m.gas → ∃ e : Evm fork Nat, (processMessage fork m s u).map Subtype.val = .ok e ∧
      e.error = some .revert) := by
  have result := decidesOfRun (ss := u) hf hc hv hp (fun _ hg => occupiedRun hf hb hd live hg)
  refine ⟨fun e run ok => (result.1 e run ok).1, ?_⟩
  intro gas
  obtain ⟨e, run, bad | ok⟩ := result.2 gas
  · exact ⟨e,run,bad.2⟩
  exact ok.1.elim

theorem onUninstall_sound_hypotheses (imm : Immutables) :
    ∃ (m : Message .shapella) (s : TransactionState) (b : ByteArray) (ids : List Nat)
        (e : Evm .shapella Nat),
      (.shapella : Fork) ≤ .shapella ∧ m.code = codeWith imm ∧ m.data = uninstallData b ∧
      m.value = 0 ∧ precompileAddress .shapella m = none ∧ CanStore m s ∧ b.size < 2 ^ 61 ∧
      Linked s m.currentTarget m.caller ids ∧
      (processMessage .shapella m s .empty).map Subtype.val = .ok e ∧ e.error = none ∧
      uninstalls s e.state m.currentTarget m.caller ids := by
  let m := exampleMessage imm .shapella (uninstallData .empty) 380000
  have can : CanStore m emptyRoot := ⟨rfl,accountPresent⟩
  have path : Linked emptyRoot m.currentTarget m.caller [] := fun live => (live emptyTotal).elim
  obtain ⟨e, run, bad | ok⟩ := (onUninstall_sound (m := m) (imm := imm) (b := .empty) .empty
    (by decide) rfl rfl rfl rfl can (by decide) path).2 (Nat.le_refl _)
  · exact (bad.1 trivial).elim
  exact ⟨m,emptyRoot,.empty,[],e,by decide,rfl,rfl,rfl,rfl,can,by decide,path,run,ok.2.1,ok.2.2.2⟩

theorem onInstall_initialized_hypotheses (imm : Immutables) :
    ∃ (m : Message .shapella) (s : TransactionState) (b : ByteArray) (e : Evm .shapella Nat),
      (.shapella : Fork) ≤ .shapella ∧ m.code = codeWith imm ∧ m.data = installData b ∧
      m.value = 0 ∧ precompileAddress .shapella m = none ∧ b.size < 2 ^ 61 ∧
      total (read s m.currentTarget (slot m.caller 0)) ≠ 0 ∧
      (processMessage .shapella m s .empty).map Subtype.val = .ok e ∧ e.error = some .revert := by
  obtain ⟨s, _, live⟩ := liveExample
  let m := exampleMessage imm .shapella (installData .empty) 5000
  have occupied : total (read s m.currentTarget (slot m.caller 0)) ≠ 0 := by
    change total (read s 0 (slot 0 0)) ≠ 0
    rw [live]; decide
  obtain ⟨e, run, err⟩ := (onInstall_initialized (m := m) (imm := imm) (b := .empty) .empty
    (by decide) rfl rfl rfl rfl (by decide) occupied).2 (Nat.le_refl _)
  exact ⟨m,s,.empty,e,by decide,rfl,rfl,rfl,rfl,by decide,occupied,run,err⟩

end WeightedValidator
