import WeightedValidator.Proofs.InstallCompare
import WeightedValidator.Proofs.Occupied

namespace WeightedValidator.Config.Install

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}
  {i n id amount p size cost : Nat} {tail : List U256}
  {flag key q salt : U256} {facts : List (Nat × ByteArray)} {Q : Evm fork Nat → Prop}

variable {xs : List Pair} {target : Nat}

def endPointer (n : Nat) := (192+64*n)+32+(192+64*n)

theorem canonical (hf : .shapella ≤ fork)
    (hd : message.data = installData (payload xs target salt))
    (hn : xs.length ≤ 256) (hq : target < 2 ^ 24)
    (hi : ∀ x ∈ xs.map Prod.fst, x < 2 ^ 160)
    (hw : ∀ x ∈ xs.map Prod.snd, x < 2 ^ 24)
    (hg : 57000000 + cost ≤ gas)
    (post : ∀ S g, cost ≤ g → 96 ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0xf29
        [keccak (payload xs target salt),salt,w target,w (160+32*xs.length),128#256,
          w (192+64*xs.length),68#256,314#256,0x6d61fe70#256]
        S ((64,wordBytes (w (endPointer xs.length))) :: decoded xs) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xe91
      [w (192+64*xs.length),68#256,314#256,0x6d61fe70#256] 96 [(64,wordBytes 128#256)]
      gas s ss .empty) Q := by
  refine decodePayload (cost := 29000000 + cost) hf hd hn hq hi hw (by omega) ?_
  intro S G low ge lim
  refine hashPayload (cost := 28500000 + cost) hf hd hn lim (by omega) ?_
  intro S₁ G₁ low₁ ge₁ lim₁
  unfold encodeArgs loaded
  simp only [List.cons_append,List.nil_append]
  refine encodeIds (xs := xs) (cost := 14500000 + cost) hf (by simp) hn hi
    (by omega) (by omega) lim₁ (by omega) ?_
  intro S₂ G₂ low₂ ge₂ lim₂
  refine encodeWeights (cost := 500000 + cost) hf (by simp) hn hw
    (by omega) (by omega) lim₂ (by omega) ?_
  intro S₃ G₃ low₃ ge₃ lim₃
  refine encodeEndWords (cost := 100000 + cost) (by simp) hq
    (by omega) (by omega) lim₃ (by omega) ?_
  intro S₄ G₄ low₄ ge₄ lim₄
  rw [Nat.add_assoc (192 + 64 * xs.length + 32)]
  refine compareWords (cost := cost) (by simp) (payloadSize xs target salt)
    (by omega) (by omega) (decodedArrays (Nat.le_refl _)) lim₄ (by omega) ?_
  exact fun S' g budget room upper => post S' g budget (by omega) upper

theorem installEmpty (hf : .shapella ≤ fork)
    (hd : message.data = installData (payload xs target salt))
    (empty : total (read s message.currentTarget (slot message.caller 0)) = 0)
    (hn : xs.length ≤ 256) (hq : target < 2 ^ 24)
    (hi : ∀ x ∈ xs.map Prod.fst, x < 2 ^ 160)
    (hw : ∀ x ∈ xs.map Prod.snd, x < 2 ^ 24)
    (hg : 58000000 + cost ≤ gas)
    (post : ∀ r v S g, cost ≤ g → ReadsAs r s → 96 ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0xf29
        [keccak (payload xs target salt),salt,w target,w (160+32*xs.length),128#256,
          w (192+64*xs.length),68#256,314#256,0x6d61fe70#256]
        S ((64,wordBytes (w (endPointer xs.length))) :: decoded xs) g r v .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0 [] 0 [] gas s ss .empty) Q := by
  refine Triple.seq (installEntry (gas := gas) (imm := imm) (s := s) (ss := ss)
    hf (by rw [payloadSize]; omega) hd (by omega)).toG ?_
  rintro e ⟨g, low, hk⟩
  suffices body : HoareG fork (Known (codeWith imm) message 0xe3f
      [w (payload xs target salt).size,68#256,314#256,0x6d61fe70#256]
      96 [(64,wordBytes 128#256)] g s ss .empty) Q from body e hk
  cfg_to 0xe4e
  refine loadThen (cost := 57500000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g' low' same
  simp only [Nat.reduceAdd]
  cfg_to 0xe58
  rw [lowBits, ← slot, isZero_w (Nat.lt_trans (totalBound _) (by decide)),ite_eq_left empty]
  cfg_to 0xe91
  rw [payloadSize]
  exact keepMem (canonical (cost := cost) hf hd hn hq hi hw (by omega)
    (fun S G budget => post r v S G budget same)) (by simp)

end WeightedValidator.Config.Install
