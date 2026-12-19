import WeightedValidator.Proofs.WeightStore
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

-- Compose the weight checks, the packed writes and the conditional call to _rekey.
set_option maxHeartbeats 1500000 in
theorem weightRun {id amount : Nat} (hf : .shapella ≤ fork) (hv : message.value = 0)
    (can : CanStore message s) (hi : id < 2 ^ 160) (hw : amount < 2 ^ 24)
    (hd : message.data = weightData id amount) (hg : 525000 ≤ gas) :
    HoareG fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (Result (canSetWeight (read s message.currentTarget (slot message.caller 0))
        (read s message.currentTarget (ownerSlot message.caller (w id))) amount)
        (fun z => setsWeight s z message.currentTarget message.caller id amount)) := by
  let h := read s message.currentTarget (slot message.caller 0)
  let k := ownerSlot message.caller (w id)
  let o := read s message.currentTarget k
  have length : message.data.size = 68 := by rw [hd]; unfold weightData; sz
  refine Triple.seq (weightEntry (gas := gas) (imm := imm) (s := s) (ss := ss)
    hf hv hi hw hd (by omega)).toG ?_
  rintro e ⟨g, low, hk⟩
  suffices body : HoareG fork (Known (codeWith imm) message 0x1e3e
      [w amount, w id, 314#256, 0xe35dd73d#256] 96 [(64, wordBytes 128#256)] g s ss .empty)
      (Result (canSetWeight h o amount)
        (fun z => setsWeight s z message.currentTarget message.caller id amount)) from body e hk
  cfg_to 0x2292
  refine readInstalled (cost := 518000) (by simp) hf (by omega) (by validator_dest)
    (fun zero v => v.1 zero) ?_
  intro r v g₁ low₁ same _ live
  let tail := [w amount,w id,314#256,0xe35dd73d#256]
  refine checkWeight (cost := 517000) (dest := 0x1e87) (h := h) (o := o) (rest := 256#256 :: tail)
    hf hw (by omega) (by simp [tail]) (.inl ⟨rfl,rfl,rfl,rfl,_,rfl,rfl⟩) (fun v => v.2.1) ?_
  intro g₂ low₂ pos
  unfold tail
  refine readOwner (cost := 513000) (dest := 0x1f07) (jump := 0x1f39#256)
    (cond := sub 0 (w (weight (read r message.currentTarget k))))
    (rest := tail) hi hf (by simp) low₂ (.inr (.inl ⟨rfl,rfl,rfl,rfl⟩)) rfl ?_
  intro b c g₃ low₃ reads
  rw [read_eq same]
  refine checkWeight (cost := 510000) (dest := 0x1f39) (h := h) (o := o)
    (rest := 384#256 :: 256#256 :: tail) hf (weightBound o) (by omega) (by simp [tail])
    (.inr (.inl ⟨rfl,rfl,rfl,rfl,rfl⟩)) (fun v => v.2.2.1) ?_
  intro g₄ low₄ owned
  unfold tail
  refine weigh hf hw (by simp) low₄ (fun a => a.2.2.2) ?_
  intro g₅ low₅ le fit enough
  have before := reads.trans same
  refine weightHeader hf (canRead can before) fit hw low₅ (by simp) length ?_
  intro t a u g₆ p size low₆ layout written keyed ca
  rw [read_eq before] at written
  refine storeWeight hf ca hi hw low₆ (by simp) layout ?_
  intro d f g₇ low₇ _ record
  refine ownerEnd (amount := w amount) (id := w id) (sel := 0xe35dd73d#256)
    hf (canWrite ca record) length low₇ (by omega) (.inr ⟨rfl,rfl⟩)
    ⟨live,pos,owned,le,fit,enough⟩ ?_
  intro z updated
  rw [hd] at keyed updated
  exact ⟨t,a,d,beforeRead before written,keyed,record,updated⟩

end WeightedValidator.Config
