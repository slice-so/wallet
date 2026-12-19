import WeightedValidator.Proofs.ConfigSteps

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

/-- CALLDATACOPY copies all the bytes of the outer call. -/
theorem wholeCall {d : ByteArray} {n : Nat} (hd : d.size = n) :
    (⟨(bufferRead d 0 n).toArray⟩ : ByteArray) = d := by
  subst n
  rw [bufferRead_slice (by omega)]
  simp [slice]

def editMem (p : Nat) (sum quorum : U256) :=
  [(64, wordBytes (w p)), (256, wordBytes sum), (288, wordBytes quorum)]

def keyMem (sum quorum link mark : U256) :=
  [(416, wordBytes link), (448, wordBytes mark)] ++ editMem 480 sum quorum

/-- A log may change the substate. The facts about memory and storage survive it. -/
theorem emitThen {pc size cost : Nat} {tail : List U256} {facts : List (Nat × ByteArray)}
    {start len a b c : U256} {Q : Evm fork Nat → Prop} (hlt : pc < (codeWith imm).size)
    (hb : (codeWith imm)[pc] = 0xa3) (can : message.isStatic = false)
    (room : len = 0 ∨ start.toNat + len.toNat ≤ size)
    (bound : logCost 3 len ≤ 2100) (hg : 2100 + cost ≤ gas)
    (next : ∀ t g, cost ≤ g →
      HoareG fork (Known (codeWith imm) message (pc + 1) tail size facts g s t .empty) Q) :
    HoareG fork (Known (codeWith imm) message pc (start :: len :: a :: b :: c :: tail)
      size facts gas s ss .empty) Q := by
  intro e hk
  have he : extendMemory e.memory.size [(start, len)] = ⟨0, 0⟩ := by
    rcases room with rfl | le
    · exact extendMemory_of_length_eq_zero _ _
    · exact extendMemory_of_le (by rw [hk.2.1]; exact le)
  obtain ⟨z, hr, hz⟩ := (logGA (n := 3) (words := [a,b,c]) (rest := tail)
    (start := start) (size := len) rfl hlt hb rfl can
    (by rw [he]; change logCost 3 len + 0 ≤ gas; omega)).toG e hk.1
  rw [he] at hz
  dsimp only at hz
  rw [memoryExtend_zero, Nat.add_zero] at hz
  have eq := hz.2.2.2.2.2.1
  obtain ⟨last, steps, result⟩ := next _ (gas - logCost 3 len) (by omega) z
    ⟨by rw [eq]; exact hz, by rw [eq]; exact hk.2.1, hk.2.2.1, by rw [eq]; exact hk.2.2.2⟩
  exact ⟨last, hr.trans steps, result⟩

-- _rekey runs the copy and both hashes with the two ABI lengths and their memory layouts.
set_option maxHeartbeats 5400000 in
theorem runRekey {tail : List U256} {cost p n size : Nat} {facts kept : List (Nat × ByteArray)}
    {Q : Evm fork Nat → Prop} {sum quorum : U256}
    (hf : .shapella ≤ fork) (can : CanStore message s)
    (hg : 115000 + cost ≤ gas) (ht : tail.length ≤ 15) (hd : message.data.size = n)
    (layout : (p = 384 ∧ n = 36 ∧ size = 480 ∧ facts = editMem 384 sum quorum ∧
        kept = editMem 480 sum quorum) ∨
      (p = 480 ∧ n = 68 ∧ size = 608 ∧ ∃ x y, facts = keyMem sum quorum x y ∧
        kept = [(416, wordBytes x), (448, wordBytes y)] ++ editMem 576 sum quorum))
    (next : ∀ t u g, cost ≤ g → rekey s t message.currentTarget message.caller message.data →
      HoareG fork (Known (codeWith imm) message 0x28d3 tail size kept g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x2851 tail p facts gas s ss .empty) Q := by
  rcases layout with ⟨rfl,rfl,rfl,rfl,rfl⟩ | ⟨rfl,rfl,rfl,x,y,rfl,rfl⟩
  all_goals
    simp only [keyMem, editMem, List.cons_append, List.nil_append, w] at next ⊢
    cfg_to 0x2861
    refine loadThen (cost := 112000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
    intro r v g low same
    simp only [Nat.reduceAdd]
    cfg_to 0x39e6
    rw [hd]
    cfg_to 0x28d2
    rw [wholeCall hd]
    refine writeThen (cost := cost) hf (by validator_code) (by validator_code)
      (canRead can same) (by omega) ?_
    intro t u g' low' update
    refine Triple.consequence (next t u g' low' (beforeRead same update)) ?_ (fun _ h => h)
    intro e he
    exact he.mono (by intro f mem; simp only [List.mem_cons, List.mem_nil_iff, or_false] at mem ⊢; grind)

end WeightedValidator.Config
