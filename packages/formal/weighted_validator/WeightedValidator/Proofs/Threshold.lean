import WeightedValidator.Proofs.ThresholdStore
import WeightedValidator.Proofs.ConfigChanged
import WeightedValidator.Proofs.ConfigEntry
import WeightedValidator.Proofs.ConfigTop

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

-- Link the shared code through three internal calls, including both hash updates.
set_option maxHeartbeats 1400000 in
theorem thresholdRun {q : Nat} (hf : .shapella ≤ fork) (hv : message.value = 0)
    (can : CanStore message s) (hq : q < 2 ^ 24) (hd : message.data = thresholdData q)
    (hg : 380000 ≤ gas) :
    HoareG fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (Result (canSetThreshold (read s message.currentTarget (slot message.caller 0)) q)
        (fun z => setsThreshold s z message.currentTarget message.caller q)) := by
  let h := read s message.currentTarget (slot message.caller 0)
  have length : message.data.size = 36 := by rw [hd]; unfold thresholdData; sz
  refine Triple.seq (thresholdEntry (gas := gas) (imm := imm) (s := s) (ss := ss)
    hf hv hq hd (by omega)).toG ?_
  rintro e ⟨g, low, hk⟩
  suffices body : HoareG fork (Known (codeWith imm) message 0x1c4a
      [w q, 314#256, 0xd00c1862#256] 96 [(64, wordBytes 128#256)] g s ss .empty)
      (Result (canSetThreshold h q)
        (fun z => setsThreshold s z message.currentTarget message.caller q)) from body e hk
  cfg_to 0x2292
  refine readInstalled (cost := 370000) (by simp) hf (by omega) (by validator_dest)
    (fun zero v => v.1 zero) ?_
  intro r v g₁ low₁ same _ live
  refine checkThreshold hf hq low₁ (by decide) (fun v => v.2) ?_
  intro g₂ low₂ pos le
  refine storeThreshold hf (canRead can same) hq low₂ (by decide) ?_
  intro t u g₃ low₃ written
  have ct := canWrite (canRead can same) written
  rw [read_eq same] at written
  cfg_to 0x2851
  refine runRekey (cost := 130000) (size := 480) (kept := editMem 480 (w (total h)) (w q))
    (sum := w (total h)) (quorum := w q) hf ct (by omega) (by simp) length
    (.inl ⟨rfl,rfl,rfl,rfl,rfl⟩) ?_
  intro a b g₄ low₄ keyed
  cfg_to 0x1e03
  refine hashThen (cost := 125000) (Nat.le_trans (by decide) hf)
    (by validator_code) (by validator_code) (by omega) ?_
  intro hash sub g₅ low₅
  simp only [Nat.reduceAdd]
  cfg_to 0x2376
  have reads := (ReadsAs.refl a).recordAccountRead (EthLib.Base.toAddressMasked message.caller.toU256)
  refine runChanged hf (canRead (canWrite ct keyed) reads) (by omega) (by simp) length
    (.inl ⟨rfl,rfl,rfl⟩) ?_
  intro z updated size g₆ sub' low₆
  cfg_to 0x13b
  refine finish ⟨live, pos, le⟩ ⟨t, a, beforeRead same written, ?_, ?_⟩
  · rw [← hd]
    exact keyed
  · unfold changed at updated ⊢
    rw [read_eq reads] at updated
    rw [← hd]
    exact beforeRead reads updated

end WeightedValidator.Config
