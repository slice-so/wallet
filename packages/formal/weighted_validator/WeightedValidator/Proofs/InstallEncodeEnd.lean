import WeightedValidator.Proofs.InstallEncodeWeights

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

variable {xs : List Pair} {r target : Nat}

theorem cellsAppend (r : Nat) (as bs : List Nat) :
    cells r (as ++ bs) = cells r as ++ cells (r+32*as.length) bs := by
  induction as generalizing r with
  | nil => simp [cells]
  | cons a as ih =>
    simp only [List.cons_append,cells,ih,List.length_cons]
    rw [show r+32+32*as.length = r+32*(as.length+1) by omega]

def filled (r : Nat) (xs : List Pair) (target : Nat) (salt : U256) :=
  (r+96,wordBytes salt) :: (r+64,wordBytes (w target)) :: weightFrame r xs

theorem encoded {mem : ByteArray} (known : HoldsAll mem (filled r xs target salt)) :
    HoldsAll mem ((r,payload xs target salt) :: original xs) := by
  intro f m
  rcases List.mem_cons.mp m with rfl | m
  · have first : (r,wordBytes 128#256) ∈ filled r xs target salt := by
      simp [filled,weightFrame,idFrame]
    have room := (known _ first).1
    unfold payload
    refine cellsHold (by omega) ?_
    intro f m
    apply known
    rw [List.append_assoc,List.append_assoc] at m
    simp only [List.cons_append,List.nil_append,cells] at m
    rw [cellsAppend, List.length_map] at m
    simp only [cells,List.mem_append,List.mem_cons] at m
    simp only [filled,weightFrame,idFrame,List.mem_cons,List.mem_append]
    rw [show w salt.toNat = salt by simp [w],show w 128 = 128#256 by rfl] at m
    have e₁ : r+32+32 = r+64 := by omega
    have e₂ : r+64+32 = r+96 := by omega
    have e₃ : r+96+32 = r+128 := by omega
    have e₄ : r+128+32 = r+160 := by omega
    have e₅ : r+160+32*xs.length+32 = r+192+32*xs.length := by omega
    rw [e₁,e₂,e₃,e₄,e₅] at m
    grind
  · apply known
    simp only [filled,weightFrame,idFrame,List.mem_append,List.mem_cons]
    grind

theorem weightBounds (start : 192 + 64 * xs.length ≤ r) :
    ∀ f ∈ weightFrame r xs, f.1 + f.2.size ≤ r+64 ∨ r+128 ≤ f.1 := by
  intro f m
  rcases List.mem_append.mp m with m | m
  · have := cellsBounds m
    omega
  rcases List.mem_cons.mp m with rfl | m
  · omega
  rcases List.mem_cons.mp m with rfl | m
  · simp only [size_wordBytes]; omega
  have := (idBounds start f m).2
  omega

-- Store the two static words left in the head and return through the encoder's jump.
set_option maxHeartbeats 1300000 in
theorem encodeEndWords (ht : tail.length ≤ 13) (hq : target < 2 ^ 24)
    (start : 192 + 64 * xs.length ≤ r) (top : r ≤ 20000)
    (bound : size ≤ 131072) (hg : 110000 + cost ≤ gas)
    (post : ∀ S g, cost ≤ g → size ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0xedc
        (w (r+192+64*xs.length) :: tail) S ((r,payload xs target salt) :: original xs)
        g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x3a80
      (w xs.length :: w xs.length :: w (192+64*xs.length) :: w (r+192+64*xs.length) ::
        0 :: w r :: salt :: w target :: w (160+32*xs.length) :: 128#256 :: 0xedc#256 :: tail)
      size (weightFrame r xs) gas s ss .empty) Q := by
  cfg_to 0x3a90
  rw [add_w _ 64,mask24 hq]
  refine store (cost := 55000 + cost) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S G ge room lim low
  simp only [Nat.reduceAdd]
  rw [keep_all_apart (by intro f m; have := weightBounds start f m; omega)]
  cfg_to 0x3a95
  rw [add_w 96,Nat.add_comm 96]
  refine store (cost := 1000 + cost) (by validator_code) (by validator_code)
    lim (by omega) (by omega) ?_
  intro S' G' ge' room' lim' low'
  simp only [Nat.reduceAdd]
  rw [keep_all_apart (by
    intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp only [size_wordBytes]; omega
    · have := weightBounds start f m; omega)]
  cfg_to 0xedc
  rw [← Nat.add_assoc r 192]
  intro e h
  exact post S' _ (by omega) (by omega) lim' e
    ⟨h.1,h.2.1,h.2.2.1,encoded h.2.2.2⟩

end WeightedValidator.Config.Install
