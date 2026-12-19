import WeightedValidator.InstallPayload
import WeightedValidator.Proofs.InstallBody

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

variable {d : ByteArray} {xs ys : List Nat}

def cells : Nat → List Nat → List (Nat × ByteArray)
  | _, [] => []
  | a, x :: rest => (a,wordBytes (w x)) :: cells (a + 32) rest

def Inputs (d : ByteArray) : Nat → List Nat → Prop
  | _, [] => True
  | a, x :: rest => loadWord d a 32 = w x ∧ Inputs d (a + 32) rest

theorem packSize (xs : List Nat) : (pack xs).size = 32 * xs.length := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    rw [pack,ByteArray.size_append,size_wordBytes,ih,List.length_cons]
    omega

theorem payloadSize (pairs : List Pair) (target : Nat) (salt : U256) :
    (payload pairs target salt).size = 192 + 64 * pairs.length := by
  simp only [payload,packSize,List.length_append,List.length_cons,List.length_nil,List.length_map]
  omega

theorem packInputs (pre : ByteArray) (xs : List Nat) :
    Inputs (pre ++ pack xs) pre.size xs := by
  induction xs generalizing pre with
  | nil => trivial
  | cons x xs ih =>
    rw [pack, Inputs]
    constructor
    · rw [loadWord_eq, beAt_append_right (Nat.le_refl _),Nat.sub_self,beAt_append_left
        (by rw [size_wordBytes]; exact Nat.le_refl _), ← loadWord_eq,loadWord_wordBytes]
    · rw [← ByteArray.append_assoc]
      have h := ih (pre ++ wordBytes (w x))
      rw [ByteArray.size_append,size_wordBytes] at h
      exact h

theorem splitInputs (h : Inputs d p (xs ++ ys)) :
    Inputs d p xs ∧ Inputs d (p + 32 * xs.length) ys := by
  induction xs generalizing p with
  | nil => exact ⟨trivial,by simpa using h⟩
  | cons x xs ih =>
    obtain ⟨head,tail⟩ := h
    obtain ⟨left,right⟩ := ih tail
    refine ⟨⟨head,left⟩,?_⟩
    rw [List.length_cons,show p + 32 * (xs.length + 1) = p + 32 + 32 * xs.length by omega]
    exact right

private theorem outer (b : ByteArray) (hb : b.size % 32 = 0) :
    installData b = (beBytes 4 0x6d61fe70 ++ word 32 ++ word b.size) ++ b := by
  unfold installData encodeBytes
  rw [hb,show (32 - 0) % 32 = 0 by decide,show zeros 0 = ByteArray.empty by rfl,
    ByteArray.append_empty]
  simp only [ByteArray.append_assoc]

theorem payloadInputs {pairs : List Pair} {target : Nat}
    (hd : d = installData (payload pairs target salt)) :
    let n := pairs.length
    loadWord d 68 32 = 128#256 ∧ loadWord d 100 32 = w (160 + 32 * n) ∧
    loadWord d 132 32 = w target ∧ loadWord d 164 32 = salt ∧
    loadWord d 196 32 = w n ∧ Inputs d 228 (pairs.map Prod.fst) ∧
    loadWord d (228 + 32 * n) 32 = w n ∧ Inputs d (260 + 32 * n) (pairs.map Prod.snd) := by
  rw [outer _ (by rw [payloadSize]; omega)] at hd
  let pre := beBytes 4 0x6d61fe70 ++ word 32 ++ word (payload pairs target salt).size
  have size : pre.size = 68 := by unfold pre; sz
  unfold payload at hd
  have h := packInputs pre ([128,160 + 32 * pairs.length,target,salt.toNat,pairs.length] ++
    pairs.map Prod.fst ++ [pairs.length] ++ pairs.map Prod.snd)
  rw [size] at h
  unfold pre payload at h
  rw [← hd,List.append_assoc,List.append_assoc] at h
  simp only [List.cons_append,List.nil_append,Inputs,Nat.reduceAdd] at h
  obtain ⟨a,b,c,k,l,both⟩ := h
  obtain ⟨ids,weights⟩ := splitInputs both
  rw [List.length_map] at weights
  obtain ⟨v,ws⟩ := weights
  rw [show 228 + 32 * pairs.length + 32 = 260 + 32 * pairs.length by omega] at ws
  exact ⟨a,b,c,by simpa [w] using k,l,ids,v,ws⟩

theorem copiedPayload {pairs : List Pair} {target : Nat}
    (hd : d = installData (payload pairs target salt)) :
    (⟨(bufferRead d 68 (192 + 64 * pairs.length)).toArray⟩ : ByteArray) = payload pairs target salt := by
  rw [hd,outer _ (by rw [payloadSize]; omega),bufferRead_slice (by
    simp only [ByteArray.size_append,size_beBytes,size_word,payloadSize]; omega),slice,
    ByteArray.extract_append_eq_right (by sz) (by
      simp only [ByteArray.size_append,size_beBytes,size_word,payloadSize])]

theorem cellsBounds {f : Nat × ByteArray} (mem : f ∈ cells p xs) :
    p ≤ f.1 ∧ f.1 + f.2.size ≤ p + 32 * xs.length := by
  induction xs generalizing p with
  | nil => simp [cells] at mem
  | cons x xs ih =>
    rw [cells] at mem
    rw [List.length_cons]
    rcases List.mem_cons.mp mem with rfl | m
    · simp [size_wordBytes]; omega
    · have := ih m
      omega

theorem cellsHold {mem : ByteArray} (lo : p ≤ mem.size) (known : HoldsAll mem (cells p xs)) :
    Holds mem p (pack xs) := by
  induction xs generalizing p with
  | nil => exact holds_empty lo
  | cons x xs ih =>
    rw [cells] at known
    have first := known _ (List.mem_cons_self ..)
    rw [pack]
    refine first.append ?_
    have limit := first.1
    rw [size_wordBytes] at limit ⊢
    exact ih limit fun f m => known f (List.mem_cons_of_mem _ m)

def decoded (pairs : List Pair) :=
  let n := pairs.length
  (128,wordBytes (w n)) :: (160 + 32 * n,wordBytes (w n)) ::
    (cells 160 (pairs.map Prod.fst) ++ cells (192 + 32 * n) (pairs.map Prod.snd))

theorem decodedArrays {pairs : List Pair} (hp : 192 + 64 * pairs.length ≤ p) :
    Arrays pairs.length p (decoded pairs) := by
  refine ⟨List.mem_cons_self ..,List.mem_cons_of_mem _ (List.mem_cons_self ..),?_⟩
  intro f mem
  rcases List.mem_cons.mp mem with rfl | mem
  · simp only [size_wordBytes]; omega
  rcases List.mem_cons.mp mem with rfl | mem
  · simp only [size_wordBytes]; omega
  rcases List.mem_append.mp mem with m | m
  all_goals
    have h := cellsBounds m
    rw [List.length_map] at h
    omega

theorem decodedContents (pairs : List Pair) :
    Contents pairs.length (decoded pairs) 0 pairs := by
  suffices all : ∀ (ps : List Pair) (j : Nat),
      (∀ f ∈ cells (160 + 32 * j) (ps.map Prod.fst), f ∈ decoded pairs) →
      (∀ f ∈ cells (192 + 32 * pairs.length + 32 * j) (ps.map Prod.snd), f ∈ decoded pairs) →
      Contents pairs.length (decoded pairs) j ps by
    exact all pairs 0 (fun _ m => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_left _ m)))
      (fun _ m => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ m)))
  intro ps
  induction ps with
  | nil => exact fun _ _ _ => trivial
  | cons pair ps ih =>
    obtain ⟨x,v⟩ := pair
    intro j ids ws
    simp only [List.map_cons,cells,List.forall_mem_cons] at ids ws
    refine ⟨⟨?_,?_⟩,ih (j+1) ?_ ?_⟩
    · rw [show 128 + (32 + 32*j) = 160 + 32*j by omega]; exact ids.1
    · rw [show 160 + 32*pairs.length + (32+32*j) = 192 + 32*pairs.length + 32*j by omega]
      exact ws.1
    · rw [show 160+32*(j+1) = 160+32*j+32 by omega]; exact ids.2
    · rw [show 192+32*pairs.length+32*(j+1) = 192+32*pairs.length+32*j+32 by omega]; exact ws.2

end WeightedValidator.Config.Install
