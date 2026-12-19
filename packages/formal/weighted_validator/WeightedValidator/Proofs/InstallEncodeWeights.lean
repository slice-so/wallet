import WeightedValidator.Proofs.InstallEncodeIds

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

def weightFrame (r : Nat) (xs : List Pair) :=
  cells (r+192+32*xs.length) (xs.map Prod.snd) ++
    (r+160+32*xs.length,wordBytes (w xs.length)) ::
    (r+32,wordBytes (w (160+32*xs.length))) :: idFrame r xs

theorem idBounds (start : 192 + 64 * xs.length ≤ r) :
    ∀ f ∈ idFrame r xs, f.1 + f.2.size ≤ r+160+32*xs.length ∧
      (f.1 + f.2.size ≤ r+32 ∨ r+128 ≤ f.1) := by
  intro f m
  rcases List.mem_append.mp m with m | m
  · have h := cellsBounds m
    rw [List.length_map] at h
    omega
  rcases List.mem_cons.mp m with rfl | m
  · simp only [size_wordBytes]; omega
  rcases List.mem_cons.mp m with rfl | m
  · simp only [size_wordBytes]; omega
  have := beforeEncoding xs f m
  omega

-- Compute the second offset from the end of the first loop and reuse its end pointer.
set_option maxHeartbeats 1500000 in
theorem encodeWeights (hf : .shapella ≤ fork) (ht : tail.length ≤ 14)
    (hn : xs.length ≤ 256) (width : ∀ x ∈ xs.map Prod.snd, x < 2 ^ 24)
    (start : 192 + 64 * xs.length ≤ r) (top : r ≤ 20000)
    (bound : size ≤ 131072) (hg : 14000000 + cost ≤ gas)
    (post : ∀ S g, cost ≤ g → size ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0x3a80
        (w xs.length :: w xs.length :: w (192+64*xs.length) :: w (r+192+64*xs.length) ::
          0 :: w r :: salt :: q :: w (160+32*xs.length) :: 128#256 :: tail)
        S (weightFrame r xs) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x3a40
      (w xs.length :: w xs.length :: w (r+160+32*xs.length) :: w (160+32*xs.length) ::
        0 :: w r :: salt :: q :: w (160+32*xs.length) :: 128#256 :: tail)
      size (idFrame r xs) gas s ss .empty) Q := by
  cfg_to 0x3a4e
  rw [add_w _ 32,sub_w (by omega) (by omega),Nat.add_sub_cancel_left]
  refine store (cost := 13900000 + cost) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S G ge room lim low
  simp only [Nat.reduceAdd]
  rw [keep_all_apart (by intro f m; have := (idBounds start f m).2; omega)]
  cfg_to 0x3a50
  refine Triple.seq (load (v := w xs.length) (by validator_code) (by validator_code)
    (by omega) (by simp [idFrame,original,decoded]) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x3a53
  rw [← Nat.add_assoc r 160]
  refine store (cost := 13800000 + cost) (by validator_code) (by validator_code)
    lim (by omega) (by omega) ?_
  intro S' G' ge' room' lim' low'
  simp only [Nat.reduceAdd]
  have span : ∀ f ∈ ((r+32,wordBytes (w (160+32*xs.length))) :: idFrame r xs),
      f.1 + f.2.size ≤ r+160+32*xs.length := by
    intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp only [size_wordBytes]; omega
    · exact (idBounds start f m).1
  rw [keep_all_apart (fun f m => .inl (span f m))]
  cfg_to 0x3a5d
  simp only [add_w]
  rw [show 160 + 32*xs.length + 32 = 192 + 32*xs.length by omega,
    show 32 + (r + (160 + 32*xs.length)) = r+192+32*xs.length by omega,
    ← Nat.add_assoc r 160]
  refine encodeLoop (ids := false) (i := 0) (n := xs.length) (a := 192+32*xs.length)
    (p := r+192+32*xs.length) (xs := xs.map Prod.snd) (cost := cost)
    (tail := 0 :: w r :: salt :: q :: w (160+32*xs.length) :: 128#256 :: tail)
    (by simp; omega) (by simp) hn ?_ width (by rw [List.length_map]; omega)
    lim' (by rw [List.length_map]; omega) ?_ ?_
  · intro f m
    simp only [idFrame,original,decoded,List.mem_cons,List.mem_append]
    grind
  · intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp only [size_wordBytes]; omega
    · exact Nat.le_trans (span f m) (by omega)
  intro U g low'' ge'' lim''
  rw [List.length_map,show 192+32*xs.length+32*xs.length = 192+64*xs.length by omega,
    show r+192+32*xs.length+32*xs.length = r+192+64*xs.length by omega]
  exact post U g low'' (by omega) lim''

end WeightedValidator.Config.Install
