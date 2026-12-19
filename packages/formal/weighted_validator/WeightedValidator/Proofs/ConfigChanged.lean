import WeightedValidator.Proofs.ConfigHash

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {tail : List U256} {logged sum quorum hash : U256}
  {size p n : Nat} {Q : Evm fork Nat → Prop}

theorem keepMem {pc : Nat} {facts keep : List (Nat × ByteArray)}
    (next : HoareG fork (Known (codeWith imm) message pc tail size keep gas s ss .empty) Q)
    (sub : ∀ f ∈ keep, f ∈ facts) :
    HoareG fork (Known (codeWith imm) message pc tail size facts gas s ss .empty) Q :=
  Triple.consequence next (fun _ h => h.mono sub) (fun _ h => h)

/-- At the end of _changed the four callers discard different numbers of locals. -/
def Returns (imm : Immutables) (message : Message fork) (tail : List U256)
    (s : TransactionState) (Q : Evm fork Nat → Prop) :=
  ∀ (size g : Nat) (u : Substate), 100 ≤ g →
    HoareG fork (Known (codeWith imm) message 0x245a tail size [] g s u .empty) Q

theorem returnChange {a b c : U256} {facts : List (Nat × ByteArray)}
    (hg : 200 ≤ gas) (done : Returns imm message tail s Q) :
    HoareG fork (Known (codeWith imm) message 0x2456 (a :: b :: c :: tail)
      size facts gas s ss .empty) Q := by
  cfg_to 0x245a
  exact keepMem (done size _ ss (by omega)) (by simp)

-- The free pointer and memory high water mark depend on the ABI length and rekey branch.
set_option maxHeartbeats 5500000 in
theorem logChange (can : message.isStatic = false) (ht : tail.length ≤ 15) (hg : 4000 ≤ gas)
    (layout : (p = 576 ∧ size = 576) ∨ (p = 576 ∧ size = 608) ∨
      (p = 672 ∧ size = 672) ∨ (p = 672 ∧ size = 704))
    (done : Returns imm message tail s Q) :
    HoareG fork (Known (codeWith imm) message 0x23fa
      (hash :: 0 :: logged :: 256#256 :: tail) size (editMem p sum quorum) gas s ss .empty) Q := by
  cfg_to 0x2401
  by_cases eq : isZero logged = 0
  · rcases layout with ⟨rfl,rfl⟩ | ⟨rfl,rfl⟩ | ⟨rfl,rfl⟩ | ⟨rfl,rfl⟩
    all_goals
      unfold editMem w
      cfg_to 0x2455
      refine emitThen (cost := 200) (by validator_code) (by validator_code) can
        (by decide) (by decide) (by omega) ?_
      exact fun _ _ low => returnChange low done
  · cfg_to 0x2456
    exact returnChange (by omega) done

/-- Each case is a memory layout at the shared _changed call. -/
def EditLayout (p n size : Nat) :=
  (p = 480 ∧ n = 36 ∧ size = 480) ∨
  (p = 480 ∧ n = 68 ∧ (size = 480 ∨ size = 512)) ∨
  (p = 576 ∧ n = 36 ∧ size = 576) ∨
  (p = 576 ∧ n = 68 ∧ (size = 576 ∨ size = 608))

-- The two call lengths and different incoming memory sizes determine the two expansions.
set_option maxHeartbeats 15000000 in
theorem runChanged (hf : .shapella ≤ fork) (can : CanStore message s)
    (hg : 120000 ≤ gas) (ht : tail.length ≤ 15) (hd : message.data.size = n)
    (layout : EditLayout p n size)
    (next : ∀ t, changed s t message.currentTarget message.caller message.data →
      Returns imm message tail t Q) :
    HoareG fork (Known (codeWith imm) message 0x2376 (logged :: 256#256 :: tail)
      size (editMem p sum quorum) gas s ss .empty) Q := by
  rcases layout with ⟨rfl,rfl,rfl⟩ | ⟨rfl,rfl,rfl | rfl⟩ | ⟨rfl,rfl,rfl⟩ | ⟨rfl,rfl,rfl | rfl⟩
  all_goals
    unfold editMem w
    cfg_to 0x2386
    refine loadThen (cost := 117000) hf (by validator_code) (by validator_code) (by omega) ?_
    intro r v g low same
    simp only [Nat.reduceAdd]
    cfg_to 0x39e6
    rw [hd]
    cfg_to 0x23f9
    rw [wholeCall hd]
    refine writeThen (cost := 4000) hf (by validator_code) (by validator_code)
      (canRead can same) (by omega) ?_
    intro t u g' low' update
    have done := next t (beforeRead same update)
    simp only [Nat.reduceAdd]
    first
    | refine keepMem (logChange (sum := sum) (quorum := quorum)
        (p := 576) can.1 ht low' (by decide) done) ?_
    | refine keepMem (logChange (sum := sum) (quorum := quorum)
        (p := 672) can.1 ht low' (by decide) done) ?_
    intro f mem
    simp only [editMem, w, List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢
    grind

end WeightedValidator.Config
