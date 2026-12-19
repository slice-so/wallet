import WeightedValidator.Proofs.InstallLayout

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

variable {ids : Bool} {a stop : Nat} {base : U256} {xs : List Nat}

def decodePos (ids : Bool) := if ids then 0x3977 else 0x38e9
def decodeEnd (ids : Bool) := if ids then 0x3999 else 0x3003

def decodeStack (ids : Bool) (a p stop : Nat) (base : U256) (tail : List U256) :=
  if ids then base :: w p :: w stop :: w a :: tail
  else w a :: base :: w p :: w stop :: tail

-- The two ABI loops check distinct field widths and arrange their cursors differently.
set_option maxHeartbeats 3300000 in
theorem decodeOne (ht : tail.length ≤ 30) (ha : a < stop) (limit : stop < 2 ^ 64)
    (value : loadWord message.data a 32 = w id) (range : id < 2 ^ (if ids then 160 else 24))
    (top : p + 32 ≤ 131072) (bound : size ≤ 131072) (hg : 51000 + cost ≤ gas)
    (space : ∀ f ∈ facts, f.1 + f.2.size ≤ p)
    (post : ∀ S g, cost ≤ g → size ≤ S → p + 32 ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message (decodePos ids)
        (decodeStack ids (a+32) (p+32) stop base tail) S ((p,wordBytes (w id)) :: facts)
        g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message (decodePos ids) (decodeStack ids a p stop base tail)
      size facts gas s ss .empty) Q := by
  cases ids
  all_goals
    simp only [decodePos,decodeStack,Bool.false_eq_true,ite_true,ite_false] at range ⊢
    cfg_to 0
    rw [lessThan_w (by omega) (by omega),ite_eq_left ha]
    cfg_to 0
    rw [w_toNat (by omega),value]
    first | rw [mask24r range] | rw [mask160r range]
    rw [equal_w (by omega) (by omega),ite_eq_left rfl]
    cfg_to 0
    refine store (cost := 500 + cost) (by validator_code) (by validator_code)
      bound top (by omega) ?_
    intro S G ge room lim budget
    rw [keep_all_apart (fun f mem => .inl (space f mem))]
    simp only [Nat.reduceAdd]
  · cfg_to 0x38e9
    simp only [add_w]
    rw [Nat.add_comm 32 a]
    rw [Nat.add_comm 32 p]
    exact post S _ (by omega) ge room lim
  · cfg_to 0x3977
    simp only [add_w]
    rw [Nat.add_comm 32 a]
    exact post S _ (by omega) ge room lim

theorem decodeLoop (ht : tail.length ≤ 30) (length : a + 32 * xs.length = stop)
    (limit : stop < 2 ^ 64) (values : Inputs message.data a xs)
    (range : ∀ x ∈ xs, x < 2 ^ (if ids then 160 else 24))
    (top : p + 32 * xs.length ≤ 131072) (bound : size ≤ 131072)
    (hg : 100 + 51000 * xs.length + cost ≤ gas)
    (space : ∀ f ∈ facts, f.1 + f.2.size ≤ p)
    (post : ∀ S g, cost ≤ g → size ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message (decodeEnd ids)
        (decodeStack ids stop (p + 32 * xs.length) stop base tail)
        S (cells p xs ++ facts) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message (decodePos ids) (decodeStack ids a p stop base tail)
      size facts gas s ss .empty) Q := by
  induction xs generalizing size gas a p facts with
  | nil =>
    simp only [List.length_nil,Nat.mul_zero,Nat.add_zero] at length
    subst a
    cases ids
    all_goals
      simp only [decodePos,decodeStack,Bool.false_eq_true,ite_true,ite_false]
      cfg_to 0
      rw [lessThan_w (by omega) (by omega),ite_eq_right (Nat.lt_irrefl _)]
    · cfg_to 0x3003
      exact post size _ (by simp at hg; omega) (Nat.le_refl _) bound
    · cfg_to 0x3999
      exact post size _ (by simp at hg; omega) (Nat.le_refl _) bound
  | cons x xs ih =>
    simp only [List.length_cons] at top length hg post
    rw [Nat.mul_succ,← Nat.add_assoc 100 _ 51000,Nat.add_comm (100 + _) 51000,Nat.add_assoc 51000] at hg
    refine decodeOne (cost := 100 + 51000 * xs.length + cost) ht (by omega) limit values.1
      (range x (List.mem_cons_self ..)) (by omega) bound hg space ?_
    intro S g low ge room lim
    refine ih (by omega) values.2 (fun y hy => range y (List.mem_cons_of_mem _ hy))
      (by omega) lim low ?_ ?_
    · intro f mem
      rcases List.mem_cons.mp mem with rfl | m
      · simp [size_wordBytes]
      · exact Nat.le_trans (space f m) (by omega)
    intro S' g' low' ge' lim'
    rw [show p + 32 * (xs.length + 1) = p + 32 + 32 * xs.length by omega] at post
    refine keepMem (post S' g' low' (Nat.le_trans ge ge') lim') ?_
    intro f mem
    simp only [cells,List.mem_append,List.mem_cons] at mem ⊢
    grind

end WeightedValidator.Config.Install
