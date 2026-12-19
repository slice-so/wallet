import WeightedValidator.Proofs.InstallDigest
import WeightedValidator.Proofs.InstallEncodeEnd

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

theorem sameWord (a : U256) : equal a a = 1 := by simp [equal]

-- The second hash reads exactly the payload rebuilt in memory. Keep the two
-- Keccak applications symbolic and discharge the equality by reflexivity.
set_option maxHeartbeats 1700000 in
theorem compareWords {b : ByteArray} (ht : tail.length ≤ 10)
    (len : b.size = p) (range : 192 ≤ p) (top : p ≤ 20000)
    (data : Arrays n p facts) (bound : size ≤ 131072)
    (hg : 70000 + cost ≤ gas)
    (post : ∀ S g, cost ≤ g → size ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0xf29
        (keccak b :: tail) S ((64,wordBytes (w (p+32+p))) :: facts)
        g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xedc
      (w (p+32+p) :: keccak b :: keccak b :: tail)
      size ((p+32,b) :: (64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  cfg_to 0xedf
  refine Triple.seq (load (a := 64) (v := w p) (by validator_code) (by validator_code)
    (by decide) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0xee7
  rw [sub_w (by omega) (by omega),sub_w (b := 32) (by omega) (by omega),
    show p + (32+p) - p - 32 = p by omega]
  refine store (cost := 17000 + cost) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S G ge room lim low
  simp only [Nat.reduceAdd]
  rw [keep_all_apart (by
    intro f m
    rcases List.mem_cons.mp m with rfl | m
    · exact .inr (Nat.le_refl _)
    rcases List.mem_cons.mp m with rfl | m
    · simp only [size_wordBytes]; omega
    exact .inl (data.2.2 f m).2)]
  cfg_to 0xeeb
  refine Triple.seq (mstore_inGA (start := 64#256) (by validator_code) (by validator_code)
    (by change 64+32 ≤ S; omega) (by omega)).toG ?_
  simp only [Nat.reduceAdd]
  rw [show (64#256).toNat = 64 by decide]
  ekeep
  rw [keepLow data (by decide)]
  cfg_to 0xeed
  refine Triple.seq (load (a := p) (v := w p) (by validator_code) (by validator_code)
    (by omega) (by simp) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0xef2
  rw [add_w 32,Nat.add_comm 32 p]
  refine Triple.seq (hashWords (a := p) (p := p+32) (b := b) (by validator_code) (by validator_code)
    (by omega) (by omega) (by simp) len (by omega)) ?_
  simp only [Nat.reduceAdd]
  have charge := hashCost (a := p) (by omega)
  generalize keccak256Cost (w p) = charge' at charge ⊢
  cfg_to 0xef4
  rw [sameWord]
  cfg_to 0xf29
  rw [show p+(p+32) = p+32+p by omega]
  refine keepMem (post S _ (by omega) ge lim) ?_
  intro f m
  simp only [List.mem_cons] at m ⊢
  grind

end WeightedValidator.Config.Install
