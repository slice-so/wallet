import WeightedValidator.Proofs.WeightGuard
import WeightedValidator.Proofs.RemoveLoop
import WeightedValidator.Proofs.RemoveStore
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


-- Both branches of the proxy check reach _changed, with identical storage.
set_option maxHeartbeats 1900000 in
private theorem removeEnd {id : Nat} {sum q : U256}
    {valid : Prop} {effect : TransactionState → Prop}
    (hf : .shapella ≤ fork) (can : CanStore message s)
    (hd : message.data.size = 36) (hg : 130000 ≤ gas)
    (ok : valid) (post : ∀ z, changed s z message.currentTarget message.caller message.data → effect z) :
    HoareG fork (Known (codeWith imm) message 0x8f9
      [0,message.caller.toU256,384#256,256#256,w id,314#256,0x173825d9#256]
      576 (editMem 576 sum q) gas s ss .empty) (Result valid effect) := by
  cfg_to 0x91c
  refine hashThen (cost := 126000) (Nat.le_trans (by decide) hf)
    (by validator_code) (by validator_code) (by omega) ?_
  intro hash u g low
  simp only [Nat.reduceAdd]
  cfg_to 0x925
  generalize equal hash 0xaaa52c8cc8a0e3fd27ce756cc6b4e70c51423e9b597b11f32d3e49f8b1fc890d#256 = flag
  have same := (ReadsAs.refl s).recordAccountRead (EthLib.Base.toAddressMasked message.caller.toU256)
  by_cases emit : isZero flag = 0
  case pos =>
    unfold editMem w
    cfg_to 0x967
    refine emitThen (cost := 121000) (by validator_code) (by validator_code) can.1
      (by decide) (by decide) (by omega) ?_
    intro v g' low'
    simp only [Nat.reduceAdd]
    cfg_to 0x2376
    refine runChanged (p := 576) (sum := sum) (quorum := q) hf (canRead can same) (by omega)
      (by simp) hd (by unfold EditLayout; decide) ?_
    intro z updated size g'' sub' low''
    cfg_to 0x13b
    unfold changed at updated
    rw [read_eq same] at updated
    exact finish ok (post z (beforeRead same updated))
  cfg_to 0x2376
  refine runChanged hf (canRead can same) (by omega) (by simp) hd (by unfold EditLayout; decide) ?_
  intro z updated size g' sub' low'
  cfg_to 0x13b
  unfold changed at updated
  rw [read_eq same] at updated
  exact finish ok (post z (beforeRead same updated))

-- Compose the guard exits, arbitrary-length search, three possible data writes and hash update.
set_option maxHeartbeats 2000000 in
theorem removeRun {id prev n : Nat} (hf : .shapella ≤ fork) (hv : message.value = 0)
    (can : CanStore message s) (hi : id < 2 ^ 160)
    (hd : message.data = removeData id)
    (loc : Located s message.currentTarget message.caller id prev n)
    (hg : 520000 + 4000 * n ≤ gas) :
    HoareG fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty)
      (Result (canRemove (read s message.currentTarget (slot message.caller 0))
        (record s message.currentTarget message.caller id))
        (fun z => removes s z message.currentTarget message.caller id prev)) := by
  let h := read s message.currentTarget (slot message.caller 0)
  let k := ownerSlot message.caller (w id)
  let o := read s message.currentTarget k
  have length : message.data.size = 36 := by rw [hd]; unfold removeData; sz
  refine Triple.seq (removeEntry (gas := gas) (imm := imm) (s := s) (ss := ss)
    hf hv hi hd (by omega)).toG ?_
  rintro e ⟨g, low, hk⟩
  suffices body : HoareG fork (Known (codeWith imm) message 0x466
      [w id,314#256,0x173825d9#256] 96 [(64, wordBytes 128#256)] g s ss .empty)
      (Result (canRemove h o)
        (fun z => removes s z message.currentTarget message.caller id prev)) from body e hk
  cfg_to 0x2292
  refine readInstalled (cost := 505000 + 4000 * n) (by simp) hf (by omega) (by validator_dest)
    (fun zero v => v.1 zero) ?_
  intro r v g₁ low₁ same _ live
  let tail := [w id,314#256,0x173825d9#256]
  refine readOwner (cost := 501000 + 4000 * n) (dest := 0x4f0) (jump := 0x522#256)
    (cond := sub 0 (w (weight (read r message.currentTarget k)))) (rest := tail)
    hi hf (by simp) (by omega) (.inr (.inr ⟨rfl,rfl,rfl,rfl,rfl⟩)) rfl ?_
  intro b c g₂ low₂ reads
  rw [read_eq same]
  refine checkWeight (cost := 500000 + 4000 * n) (dest := 0x522) (h := h) (o := o)
    (rest := 384#256 :: 256#256 :: tail) hf (weightBound o) (by omega) (by simp [tail])
    (.inr (.inr ⟨rfl,rfl,rfl,rfl,rfl⟩)) (fun v => v.2.1) ?_
  intro g₃ low₃ owned
  unfold tail
  refine shrink (cost := 495000 + 4000 * n) hf (by simp) (by omega) (fun v => v) ?_
  intro g₄ low₄ left counted enough
  have ok : canRemove h o := ⟨live,owned,left,counted,enough⟩
  refine unlink (cost := 370000) hf can hi (by simp) (loc ok) (reads.trans same) (by omega) ?_
  intro d f g₅ low₅ cd splice
  refine storeShrunk hf cd ?_ low₅ (by simp) ?_
  · split
    · exact linkBound _
    · exact firstBound _
  intro t a g₆ low₆ written
  refine storeMark hf (canWrite cd written) hi low₆ (by simp) ?_
  intro y u g₇ low₇ _ mark
  refine removeEnd hf (canWrite (canWrite cd written) mark) length low₇ ok ?_
  intro z updated
  rw [hd] at updated
  exact ⟨d,t,y,splice,written,mark,updated⟩

end WeightedValidator.Config
