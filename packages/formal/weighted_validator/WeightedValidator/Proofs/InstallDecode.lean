import WeightedValidator.Proofs.InstallSecond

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

def loaded (n target : Nat) (salt : U256) :=
  [salt,w target,w (160+32*n),128#256,w (192+64*n),68#256,314#256,0x6d61fe70#256]

-- Return from the uint24 array decoder, then load the threshold and salt.
set_option maxHeartbeats 1300000 in
theorem decodeEndWords (hq : target < 2 ^ 24)
    (quorum : loadWord message.data 132 32 = w target) (last : loadWord message.data 164 32 = salt)
    (hg : 500 + cost ≤ gas)
    (post : ∀ g, cost ≤ g →
      HoareG fork (Known (codeWith imm) message 0xeaa (loaded n target salt)
        size facts g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x3003
      (w (260+64*n) :: w (160+32*n) :: w (192+64*n) :: w (260+64*n) :: weightTail n)
      size facts gas s ss .empty) Q := by
  unfold weightTail childTail
  simp only [List.cons_append,List.nil_append]
  cfg_to 0x348b
  rw [quorum,mask24r hq,equal_w (by omega) (by omega),ite_eq_left rfl]
  cfg_to 0xeaa
  rw [last]
  exact post _ (by omega)

-- Join both decoders and keep exactly the two lengths, both arrays and the free pointer.
set_option maxHeartbeats 1400000 in
theorem decodePayload (hf : .shapella ≤ fork)
    (hd : message.data = installData (payload xs target salt))
    (hn : xs.length ≤ 256) (hq : target < 2 ^ 24)
    (hi : ∀ x ∈ xs.map Prod.fst, x < 2 ^ 160)
    (hw : ∀ x ∈ xs.map Prod.snd, x < 2 ^ 24)
    (hg : 28000000 + cost ≤ gas)
    (post : ∀ S g, cost ≤ g → 96 ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0xeaa (loaded xs.length target salt)
        S ((64,wordBytes (w (192 + 64*xs.length))) :: decoded xs) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xe91
      [w (192+64*xs.length),68#256,314#256,0x6d61fe70#256] 96 [(64,wordBytes 128#256)]
      gas s ss .empty) Q := by
  obtain ⟨off,off',quorum,last,len,ids,len',ws⟩ := payloadInputs hd
  refine firstArray (cost := 27990000 + cost) hf hn off len (by omega) ?_
  intro g low
  refine decodeLoop (ids := true) (a := 228) (p := 160) (base := 128#256)
    (stop := 228 + 32*xs.length) (tail := 0 :: 0 :: 0 :: 0 :: childTail xs.length)
    (cost := 14500000 + cost) (by simp [childTail]) (by rw [List.length_map]) (by omega)
    ids hi (by rw [List.length_map]; omega) (by decide) (by rw [List.length_map]; omega)
    (by simp [size_wordBytes]) ?_
  intro S G low' ge lim
  rw [List.length_map]
  let first := (128,wordBytes (w xs.length)) :: cells 160 (xs.map Prod.fst)
  have span : ∀ f ∈ first, 96 ≤ f.1 ∧ f.1 + f.2.size ≤ 160 + 32*xs.length := by
    intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp [size_wordBytes]
    · have h := cellsBounds m
      rw [List.length_map] at h
      omega
  refine keepMem (secondArray (cost := 14000000 + cost) hf hn off' len' (by omega)
    lim (by omega) span ?_) ?_
  rotate_left
  ·
    intro f mem
    simp only [first,List.mem_cons,List.mem_append,List.mem_nil_iff] at mem ⊢
    grind
  intro S' G' low'' ge' lim'
  refine decodeLoop (ids := false) (a := 260 + 32*xs.length) (p := 192 + 32*xs.length)
    (base := w (160+32*xs.length)) (stop := 260 + 64*xs.length)
    (tail := weightTail xs.length) (cost := 1000 + cost)
    (by simp [weightTail,childTail]) (by rw [List.length_map]; omega) (by omega)
    ws hw (by rw [List.length_map]; omega) lim' (by rw [List.length_map]; omega) ?_ ?_
  · intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp only [size_wordBytes]; omega
    rcases List.mem_cons.mp m with rfl | m
    · simp [size_wordBytes]; omega
    have := span f m
    omega
  intro S'' G'' low₃ ge₃ lim₃
  rw [List.length_map,show 192 + 32*xs.length + 32*xs.length = 192 + 64*xs.length by omega]
  refine decodeEndWords (cost := cost) hq quorum last (by omega) ?_
  intro g' low₄
  refine keepMem (post S'' g' low₄ (by omega) lim₃) ?_
  intro f mem
  simp only [decoded,first,List.mem_cons,List.mem_append] at mem ⊢
  grind

end WeightedValidator.Config.Install
