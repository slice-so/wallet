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

variable {ids : Bool} {a : Nat} {xs : List Nat}

def encodePos (ids : Bool) := if ids then 0x3a0c else 0x3a5d
def encodeEnd (ids : Bool) := if ids then 0x3a40 else 0x3a80
def encodeStack (ids : Bool) (i n a p : Nat) (tail : List U256) :=
  if ids then w i :: w n :: w p :: w a :: tail
  else w i :: w n :: w a :: w p :: tail

-- Read one decoded word, apply the ABI mask and copy it to the re-encoded payload.
set_option maxHeartbeats 1400000 in
theorem encodeOne (ht : tail.length ≤ 30) (hi : i < n) (hn : n ≤ 256)
    (value : (a,wordBytes (w id)) ∈ facts) (range : id < 2 ^ (if ids then 160 else 24))
    (top : p + 32 ≤ 131072) (bound : size ≤ 131072) (hg : 51000 + cost ≤ gas)
    (space : ∀ f ∈ facts, f.1 + f.2.size ≤ p)
    (post : ∀ S g, cost ≤ g → size ≤ S → p + 32 ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message (encodePos ids)
        (encodeStack ids (i+1) n (a+32) (p+32) tail) S ((p,wordBytes (w id)) :: facts)
        g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message (encodePos ids) (encodeStack ids i n a p tail)
      size facts gas s ss .empty) Q := by
  have room := space _ value
  simp only [size_wordBytes] at room
  cases ids
  all_goals
    simp only [encodePos,encodeStack,Bool.false_eq_true,ite_true,ite_false] at range ⊢
    cfg_to 0
    rw [ltStep hi hn]
    cfg_to 0
    refine Triple.seq (load (by validator_code) (by validator_code) (by omega) value (by omega)) ?_
    simp only [Nat.reduceAdd]
    cfg_to 0
    first | rw [mask24 range] | rw [mask160 range]
    refine store (cost := 500 + cost) (by validator_code) (by validator_code)
      bound top (by omega) ?_
    intro S G ge room' lim budget
    rw [keep_all_apart (fun f mem => .inl (space f mem))]
    simp only [Nat.reduceAdd]
  · cfg_to 0x3a5d
    simp only [add_w,Nat.add_comm 1 i,Nat.add_comm 32 p]
    exact post S _ (by omega) ge room' lim
  · cfg_to 0x3a0c
    simp only [add_w,Nat.add_comm 1 i,Nat.add_comm 32 a]
    exact post S _ (by omega) ge room' lim

theorem encodeLoop (ht : tail.length ≤ 30) (length : i + xs.length = n)
    (limit : n ≤ 256) (values : ∀ f ∈ cells a xs, f ∈ facts)
    (range : ∀ x ∈ xs, x < 2 ^ (if ids then 160 else 24))
    (top : p + 32 * xs.length ≤ 131072) (bound : size ≤ 131072)
    (hg : 100 + 51000 * xs.length + cost ≤ gas)
    (space : ∀ f ∈ facts, f.1 + f.2.size ≤ p)
    (post : ∀ S g, cost ≤ g → size ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message (encodeEnd ids)
        (encodeStack ids n n (a + 32 * xs.length) (p + 32 * xs.length) tail)
        S (cells p xs ++ facts) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message (encodePos ids) (encodeStack ids i n a p tail)
      size facts gas s ss .empty) Q := by
  induction xs generalizing size gas a i p facts with
  | nil =>
    simp only [List.length_nil,Nat.add_zero] at length
    subst i
    cases ids
    all_goals
      simp only [encodePos,encodeStack,Bool.false_eq_true,ite_true,ite_false]
      cfg_to 0
      rw [lessThan_w (by omega) (by omega),ite_eq_right (Nat.lt_irrefl _)]
    · cfg_to 0x3a80
      exact post size _ (by simp at hg; omega) (Nat.le_refl _) bound
    · cfg_to 0x3a40
      exact post size _ (by simp at hg; omega) (Nat.le_refl _) bound
  | cons x xs ih =>
    simp only [List.length_cons] at top length hg post
    rw [Nat.mul_succ,← Nat.add_assoc 100 _ 51000,Nat.add_comm (100 + _) 51000,Nat.add_assoc 51000] at hg
    rw [cells] at values
    refine encodeOne (cost := 100 + 51000 * xs.length + cost) ht (by omega) limit
      (values _ (List.mem_cons_self ..)) (range x (List.mem_cons_self ..)) (by omega) bound hg space ?_
    intro S g low ge room lim
    refine ih (a := a + 32) (by omega) ?_ (fun y hy => range y (List.mem_cons_of_mem _ hy))
      (by omega) lim low ?_ ?_
    · exact fun f mem => List.mem_cons_of_mem _ (values f (List.mem_cons_of_mem _ mem))
    · intro f mem
      rcases List.mem_cons.mp mem with rfl | m
      · simp [size_wordBytes]
      · exact Nat.le_trans (space f m) (by omega)
    intro S' g' low' ge' lim'
    rw [show p + 32 * (xs.length + 1) = p + 32 + 32 * xs.length by omega,
      show a + 32 * (xs.length + 1) = a + 32 + 32 * xs.length by omega] at post
    refine keepMem (post S' g' low' (Nat.le_trans ge ge') lim') ?_
    intro f mem
    simp only [cells,List.mem_append,List.mem_cons] at mem ⊢
    grind

end WeightedValidator.Config.Install
