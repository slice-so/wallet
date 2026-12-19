import WeightedValidator.Proofs.AddStore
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

-- Compose the dispatcher, both record reads and all three writes at their actual return PCs.
set_option maxHeartbeats 1300000 in
theorem addRun {id amount : Nat} (hf : .shapella ≤ fork) (hv : message.value = 0)
    (can : CanStore message s) (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24)
    (hd : message.data = addData id amount) (hg : 400000 ≤ gas) :
    HoareG fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (Result (canAdd (read s message.currentTarget (slot message.caller 0))
        (read s message.currentTarget (ownerSlot message.caller (w id))) message.caller id amount)
        (fun z => adds s z message.currentTarget message.caller id amount)) := by
  let h := read s message.currentTarget (slot message.caller 0)
  let k := ownerSlot message.caller (w id)
  have length : message.data.size = 68 := by rw [hd]; unfold addData; sz
  refine Triple.seq (addEntry (gas := gas) (imm := imm) (s := s) (ss := ss)
    hf hv hi hw hd (by omega)).toG ?_
  rintro e ⟨g, low, hk⟩
  suffices body : HoareG fork (Known (codeWith imm) message 0x978
      [w amount, w id, 314#256, 0x6310492f#256] 96 [(64, wordBytes 128#256)] g s ss .empty)
      (Result (canAdd h (read s message.currentTarget k) message.caller id amount)
        (fun z => adds s z message.currentTarget message.caller id amount)) from body e hk
  cfg_to 0x2292
  refine readInstalled (cost := 390000) (by simp) hf (by omega) (by validator_dest)
    (fun zero v => v.1 zero) ?_
  intro r v g₁ low₁ same _ live
  refine checkNewId hf hi hw (by simp) low₁ (fun a => ⟨a.2.1, a.2.2.1, a.2.2.2.1⟩) ?_
  intro g₂ low₂ other nz pos
  refine readOwner (cost := 385000) (dest := 0xae0) (jump := 0xb12#256)
    (cond := isZero (w (weight (read r message.currentTarget k))))
    (rest := [w amount, w id, 314#256, 0x6310492f#256])
    hi hf (by simp) low₂ (.inl ⟨rfl,rfl,rfl,rfl⟩) rfl ?_
  intro b c g₃ low₃ reads
  rw [read_eq same]
  refine checkUnused hf (by simp) low₃ (fun a => ?_) ?_
  · obtain ⟨-, -, -, -, free, unmarked, room, -⟩ := a
    exact ⟨free, unmarked, room⟩
  intro g₄ low₄ free unmarked room
  have before := reads.trans same
  refine storeNew hf (canRead can before) hi hw low₄ (by simp) ?_
  intro t u g₅ low₅ _ new
  have ct := canWrite (canRead can before) new
  rw [read_eq before] at new
  refine grow hf hw room (by simp) low₅ (fun a => a.2.2.2.2.2.2.2) ?_
  intro g₆ low₆ fit
  refine storeGrown hf ct hi fit room low₆ (by simp) ?_
  intro a d g₇ low₇ written
  refine ownerEnd (amount := w amount) (id := w id) (sel := 0x6310492f#256)
    hf (canWrite ct written) length (by omega) (.inr ⟨rfl,.inl rfl⟩)
    (.inl ⟨rfl,_,rfl⟩) ⟨live,other,nz,pos,free,unmarked,room,fit⟩ ?_
  intro z updated
  rw [hd] at updated
  exact ⟨t,a,beforeRead before new,written,updated⟩

end WeightedValidator.Config
