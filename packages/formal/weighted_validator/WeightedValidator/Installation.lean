import WeightedValidator.LifecycleResults
import WeightedValidator.Proofs.InstallCanonical

namespace WeightedValidator

open EthLib.Base (Fork Address U256)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open BytecodeLogic Config Config.Install

variable {imm : Immutables} {fork : Fork} {m : Message fork} {s : TransactionState}
  {xs : List Pair} {target : Nat} {salt : U256}

/-- Canonical equal-length arrays, with each id and weight in its ABI range.
Repeated ids and ids with removal marks are allowed as inputs. -/
theorem onInstall_sound (u : Substate) (hf : .shapella ≤ fork)
    (hc : m.code = codeWith imm) (hd : m.data = installData (payload xs target salt))
    (hv : m.value = 0) (hp : precompileAddress fork m = none)
    (can : CanStore m s) (hn : xs.length ≤ 256) (hq : target < 2 ^ 24)
    (hi : ∀ x ∈ xs.map Prod.fst, x < 2 ^ 160)
    (hw : ∀ x ∈ xs.map Prod.snd, x < 2 ^ 24)
    (sep : Separated m.caller xs) :
    Decides m s u (58610000 + 880000 * xs.length)
      (Ready s m.currentTarget m.caller xs target)
      (fun z => fills s z m.currentTarget m.caller xs target (keccak (payload xs target salt))) := by
  refine decidesOfRun hf hc hv hp ?_
  intro g hg
  by_cases empty : total (read s m.currentTarget (slot m.caller 0)) = 0
  · refine installEmpty (cost := 610000 + 880000 * xs.length)
      hf hd empty hn hq hi hw (by omega) ?_
    intro r v S G low same ge lim
    unfold endPointer
    exact fillRoot hf (canRead can same) same empty hn hq hi hw sep
      (decodedArrays (by omega)) (decodedContents xs) (by omega) (by omega) ge lim low
  refine Triple.consequence
    (occupiedRun hf (by rw [payloadSize]; omega) hd empty (by omega)) (fun _ h => h) ?_
  rintro e ⟨stop, h | h⟩
  · exact ⟨stop,.inl ⟨fun ok => empty ok.1,h.2⟩⟩
  exact h.1.elim

/-- An empty pair of arrays reaches the length check with an uninitialized root. -/
theorem onInstall_sound_hypotheses (imm : Immutables) :
    ∃ (m : Message .shapella) (s : TransactionState) (xs : List Pair)
        (target : Nat) (salt : U256) (e : Evm .shapella Nat),
      (.shapella : Fork) ≤ .shapella ∧ m.code = codeWith imm ∧
      m.data = installData (payload xs target salt) ∧ m.value = 0 ∧
      precompileAddress .shapella m = none ∧ CanStore m s ∧ xs.length ≤ 256 ∧
      target < 2 ^ 24 ∧ (∀ x ∈ xs.map Prod.fst, x < 2 ^ 160) ∧
      (∀ x ∈ xs.map Prod.snd, x < 2 ^ 24) ∧ Separated m.caller xs ∧
      total (read s m.currentTarget (slot m.caller 0)) = 0 ∧
      (processMessage .shapella m s .empty).map Subtype.val = .ok e ∧ e.error = some .revert := by
  let m := exampleMessage imm .shapella (installData (payload [] 1 0)) 58610000
  have can : CanStore m emptyRoot := ⟨rfl,accountPresent⟩
  have sep : Separated m.caller [] := by simp [Separated]
  obtain ⟨e, run, h | h⟩ := (onInstall_sound (m := m) (imm := imm) (xs := [])
    (target := 1) (salt := 0) .empty (by decide) rfl rfl rfl rfl can (by decide)
    (by decide) (by simp) (by simp) sep).2 (Nat.le_refl _)
  · exact ⟨m,emptyRoot,[],1,0,e,by decide,rfl,rfl,rfl,rfl,can,by decide,by decide,
      by simp,by simp,sep,emptyTotal,run,h.2⟩
  exact (Nat.lt_irrefl 0 h.1.2.1).elim

-- Build-time interpreter test of the successful branch, including both links and hashes.
private def installationExample : Bool :=
  let imm : Immutables := ⟨0, 1, keccak "WeightedValidator".toUTF8, keccak "0.0.1".toUTF8,
    keccak (domainBytes 0 1)⟩
  let bytes := payload [(3,2),(4,7)] 6 8
  let m := exampleMessage imm .shapella (installData bytes) 2000000
  match processMessage (Meter := Nat) .shapella m emptyRoot .empty with
  | .error _ => false
  | .ok e =>
    let s := e.val.state
    e.val.error.isNone && e.val.output == ByteArray.empty &&
    read s 0 (slot 0 0) == header 0 9 6 4 2 &&
    record s 0 0 3 == owner 0 2 0 false && record s 0 0 4 == owner 0 7 3 false &&
    read s 0 (slot 0 2) == keccak bytes && read s 0 (slot 0 3) == keccak bytes

#guard installationExample

end WeightedValidator
