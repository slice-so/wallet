import WeightedValidator.Proofs.InstallEncodeLoop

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

variable {xs : List Pair} {r : Nat}

def original (xs : List Pair) :=
  (64,wordBytes (w (192 + 64*xs.length))) :: decoded xs

theorem beforeEncoding (xs : List Pair) :
    ∀ f ∈ original xs, f.1 + f.2.size ≤ 192 + 64*xs.length := by
  intro f m
  rcases List.mem_cons.mp m with rfl | m
  · simp only [size_wordBytes]; omega
  · exact ((decodedArrays (pairs := xs) (Nat.le_refl _)).2.2 f m).2

def idFrame (r : Nat) (xs : List Pair) :=
  cells (r+160) (xs.map Prod.fst) ++
    (r+128,wordBytes (w xs.length)) :: (r,wordBytes 128#256) :: original xs

-- The two dynamic stores bracket a read of the first array length.
set_option maxHeartbeats 1300000 in
theorem encodeIds (hf : .shapella ≤ fork) (ht : tail.length ≤ 14)
    (hn : xs.length ≤ 256) (width : ∀ x ∈ xs.map Prod.fst, x < 2 ^ 160)
    (start : 192 + 64 * xs.length ≤ r) (top : r ≤ 20000)
    (bound : size ≤ 131072) (hg : 14000000 + cost ≤ gas)
    (post : ∀ S g, cost ≤ g → size ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0x3a40
        (w xs.length :: w xs.length :: w (r+160+32*xs.length) :: w (160+32*xs.length) ::
          0 :: w r :: salt :: q :: w (160+32*xs.length) :: 128#256 :: tail)
        S (idFrame r xs) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x39f1
      (w r :: salt :: q :: w (160+32*xs.length) :: 128#256 :: tail)
      size (original xs) gas s ss .empty) Q := by
  cfg_to 0x39f6
  refine store (cost := 13900000 + cost) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S G ge room lim low
  simp only [Nat.reduceAdd]
  rw [keep_all_apart (fun f mem => .inl (Nat.le_trans (beforeEncoding xs f mem) start))]
  cfg_to 0x39f8
  refine Triple.seq (load (a := 128) (v := w xs.length) (by validator_code) (by validator_code)
    (by decide) (by simp [original,decoded]) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x39fe
  rw [add_w _ 128]
  refine store (cost := 13800000 + cost) (by validator_code) (by validator_code)
    lim (by omega) (by omega) ?_
  intro S' G' ge' room' lim' low'
  simp only [Nat.reduceAdd]
  have span : ∀ f ∈ ((r,wordBytes 128#256) :: original xs), f.1 + f.2.size ≤ r+128 := by
    intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp [size_wordBytes]
    · have := beforeEncoding xs f m
      omega
  rw [keep_all_apart (fun f m => .inl (span f m))]
  cfg_to 0x3a0c
  rw [add_w _ 160]
  refine encodeLoop (ids := true) (i := 0) (n := xs.length) (a := 160)
    (p := r+160) (xs := xs.map Prod.fst) (cost := cost)
    (tail := 0 :: w r :: salt :: q :: w (160+32*xs.length) :: 128#256 :: tail)
    (by simp; omega) (by simp) hn ?_ width (by rw [List.length_map]; omega)
    lim' (by rw [List.length_map]; omega) ?_ ?_
  · intro f m
    simp only [original,decoded,List.mem_cons,List.mem_append]
    grind
  · intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp only [size_wordBytes]; omega
    · exact Nat.le_trans (span f m) (by omega)
  intro U g low'' ge'' lim''
  rw [List.length_map]
  exact post U g low'' (by omega) lim''

end WeightedValidator.Config.Install
