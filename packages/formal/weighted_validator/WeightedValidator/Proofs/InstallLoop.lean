import WeightedValidator.Proofs.InstallUnique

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

def Contents (n : Nat) (facts : List (Nat × ByteArray)) : Nat → List Pair → Prop
  | _, [] => True
  | j, (x,v) :: xs => Element n j x v facts ∧ Contents n facts (j + 1) xs

theorem preserve {self a : Address} {t : TransactionState} {xs : List Pair}
    (good : Valid s self a xs) (same : ∀ y ∈ xs, record t self a y.1 = record s self a y.1) :
    Valid t self a xs := by
  induction xs with
  | nil => trivial
  | cons pair xs ih =>
    obtain ⟨x,v⟩ := pair
    obtain ⟨a₁,a₂,a₃,a₄,a₅,a₆,a₇,a₈,a₉,rest⟩ := good
    have eq : record t self a x = record s self a x := same (x,v) (List.mem_cons_self ..)
    unfold Valid
    rw [eq]
    exact ⟨a₁,a₂,a₃,a₄,a₅,a₆,a₇,a₈,a₉,ih rest (fun y mem => same y (List.mem_cons_of_mem _ mem))⟩

theorem tailValid {self a : Address} {t : TransactionState} {xs : List Pair}
    (push : steps s t self a id amount) (hw : amount < 2 ^ 24) (pos : amount ≠ 0)
    (distinct : (slot a 0).toBeBytes ≠ (ownerSlot a (w id)).toBeBytes)
    (apart : ∀ y ∈ xs, (slot a 0).toBeBytes ≠ (ownerSlot a (w y.1)).toBeBytes) :
    Valid t self a xs ↔
      (∀ y ∈ xs, (ownerSlot a (w y.1)).toBeBytes ≠ (ownerSlot a (w id)).toBeBytes) ∧ Valid s self a xs := by
  have same : ∀ y ∈ xs, (ownerSlot a (w y.1)).toBeBytes ≠ (ownerSlot a (w id)).toBeBytes →
      record t self a y.1 = record s self a y.1 := by
    obtain ⟨u,put,link⟩ := push
    intro y mem ne
    exact (link.other _ _ (.inr (Ne.symm (apart y mem)))).trans (put.other _ _ (.inr ne))
  constructor
  · intro good
    have sep := unique good push hw pos distinct
    exact ⟨sep,preserve good (fun y m => (same y m (sep y m)).symm)⟩
  · rintro ⟨sep,good⟩
    exact preserve good fun y m => same y m (sep y m)

/-- The suffix invariant relates the current records, checked total and free
pointer to the remaining owner/weight pairs. A repeated key fails on the read
of the positive weight stored by the earlier iteration. -/
theorem ownerLoop {xs : List Pair} (hf : .shapella ≤ fork) (can : CanStore message s)
    (ht : tail.length ≤ 5) (hn : n ≤ 256) (atIndex : i + xs.length = n)
    (data : Arrays n p facts) (contents : Contents n facts i xs)
    (ids : ∀ x ∈ xs.map Prod.fst, x < 2 ^ 160)
    (weights : ∀ x ∈ xs.map Prod.snd, x < 2 ^ 24)
    (apart : ∀ y ∈ xs, (slot message.caller 0).toBeBytes ≠ (ownerSlot message.caller (w y.1)).toBeBytes)
    (bad : ¬ (Valid s message.currentTarget message.caller xs ∧
        total (read s message.currentTarget (slot message.caller 0)) +
          (xs.map Prod.snd).sum < 2 ^ 24) → Closes Q)
    (hp : 128 ≤ p) (top : p + 192 * xs.length + 64 ≤ 131072)
    (hs : 96 ≤ size) (bound : size ≤ 131072) (hg : 1000 + 880000 * xs.length + cost ≤ gas)
    (post : ∀ t u g size', cost ≤ g → CanStore message t → 96 ≤ size' → size' ≤ 131072 →
      Valid s message.currentTarget message.caller xs →
      Pushes message.currentTarget message.caller s t xs →
      total (read t message.currentTarget (slot message.caller 0)) =
        total (read s message.currentTarget (slot message.caller 0)) + (xs.map Prod.snd).sum →
      HoareG fork (Known (codeWith imm) message 0x15ea
        (frame n n flag key salt q tail)
        size' ((64,wordBytes (w (p + 192 * xs.length))) :: facts) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x10a2 (frame i n flag key salt q tail)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  induction xs generalizing i p s ss gas size with
  | nil =>
    simp only [List.length_nil,Nat.add_zero] at atIndex
    subst i
    unfold frame
    cfg_to 0x10a4
    refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
      (List.mem_cons_of_mem _ data.1) (by omega)) ?_
    simp only [Nat.reduceAdd]
    cfg_to 0x10ab
    rw [lessThan_w (by omega) (by omega),ite_eq_right (Nat.lt_irrefl n)]
    cfg_to 0x15ea
    exact post s ss _ size (by simp at hg; omega) can hs bound trivial .nil rfl
  | cons pair xs ih =>
    obtain ⟨x,v⟩ := pair
    obtain ⟨elem,rest⟩ := contents
    simp only [List.map_cons,List.forall_mem_cons] at ids weights apart
    obtain ⟨hid,ids⟩ := ids
    obtain ⟨hw,weights⟩ := weights
    obtain ⟨distinct,apart⟩ := apart
    simp only [List.length_cons,List.map_cons,List.sum_cons] at atIndex top hg bad
    rw [Nat.mul_succ] at hg
    rw [← Nat.add_assoc 1000 _ 880000,Nat.add_comm (1000 + _) 880000, Nat.add_assoc 880000] at hg
    refine loopStep (cost := 1000 + 880000 * xs.length + cost)
      hf can ht (by omega) hn data elem hid hw ?_ distinct hp (by omega) hs bound hg ?_
    · intro failed
      refine bad ?_
      rintro ⟨⟨_,_,other,nz,pos,unused,fresh,_⟩,fit⟩
      exact failed ⟨⟨other,nz,pos⟩,⟨unused,fresh⟩,by omega⟩
    intro t u g S low can' room lim other nz pos unused fresh fit push
    have iffTail := tailValid push hw pos distinct apart
    have total' : total (read t message.currentTarget (slot message.caller 0)) =
        total (read s message.currentTarget (slot message.caller 0)) + v := by
      obtain ⟨_,_,stored⟩ := push
      have stored' : read t message.currentTarget (slot message.caller 0) =
          putTotal (putHead (read s message.currentTarget (slot message.caller 0)) x) v := stored.written
      rw [stored',increment _ (by rw [headTotal]; omega),headTotal]
    refine ih can' (by omega) (data.more (by omega)) rest ids weights apart ?_
      (by omega) (by omega) (by omega) lim low ?_
    · intro failed
      refine bad ?_
      rintro ⟨⟨_,_,_,_,_,_,_,_,sep,tailGood⟩,ok⟩
      exact failed ⟨iffTail.mpr ⟨sep,tailGood⟩,by omega⟩
    intro z a g' size' low' cz room' lim' valid writes sum
    obtain ⟨sep,tailGood⟩ := iffTail.mp valid
    have step := post z a g' size' low' cz room' lim'
      ⟨hid,hw,other,nz,pos,unused,fresh,distinct,sep,tailGood⟩ (.cons push writes)
    simp only [List.length_cons,List.map_cons,List.sum_cons] at step
    rw [show p + 192 * (xs.length + 1) = p + 192 + 192 * xs.length by omega] at step
    exact step (by omega)

end WeightedValidator.Config.Install
