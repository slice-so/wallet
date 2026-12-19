import WeightedValidator.Proofs.Count

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

theorem signatureRead {sender hash pos k : Nat} {sig : ByteArray} (hp : pos + k ≤ sig.size) :
    beAt (messageCalldata sender hash sig) (132 + pos) k = beAt sig pos k := by
  unfold messageCalldata encodeBytes
  rw [beAt_append_right (by sz), beAt_append_left (by sz), beAt_append_right (by sz)]
  simp only [ByteArray.size_append, size_beBytes, size_word, Nat.reduceAdd]
  rw [show 132 + pos - 100 - 32 = pos by omega]

variable {size : Nat} {facts : List (Nat × ByteArray)} {sig : ByteArray}
  {sender hash pos len ret : Nat} {tail : List U256}

-- The subtraction helper, bounds check and first calldata load share one cursor.
set_option maxHeartbeats 300000 in
theorem approvalKind (hf : .shapella ≤ fork)
    (hd : message.data = messageCalldata sender hash sig)
    (hp : pos < sig.size) (hl : sig.size < 2 ^ 61)
    (tail : List U256) (ht : tail.length ≤ 40) :
    Hoare fork (KnownAny (codeWith imm) message 0x3071 (w pos :: w sig.size :: w 132 :: tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x309e
        (w (EthLib.Base.byteAtOrZero sig pos).toNat :: w (sig.size - pos) :: 0 ::
          w pos :: w sig.size :: w 132 :: tail)
        size facts state substate .empty e ∨ Failed e) := by
  have hread : beAt message.data (132 + pos) 32 / 2 ^ 248 =
      (EthLib.Base.byteAtOrZero sig pos).toNat := by
    rw [hd, ← beAt_one, ← signatureRead (sig := sig) (k := 1) (sender := sender) (hash := hash) (by omega)]
    exact beAt_div _ _ 1 31
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  parse_until 12446
  cnorm [Nat.add_comm pos 132, hread]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

def kindStack (kind len pos ret : Nat) (tail : List U256) :=
  w kind :: w (len - pos) :: 0 :: w pos :: w len :: w 132 :: w ret :: tail

-- The two wallet exits join at the same stack cleanup.
theorem walletLength (hf : .shapella ≤ fork) (hl : len < 2 ^ 61)
    (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x309e (kindStack 0 len pos ret tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2478
        (w (if pos + 66 ≤ len then 66 else 0) :: w pos :: w len :: w 132 :: w ret :: tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold kindStack
  by_cases h : pos + 66 ≤ len
  · rw [ite_eq_left h]
    parse_until 9336
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · rw [ite_eq_right h]
    parse_until 9336
    exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem lengthReturn (hr : ret = 0x2e4c ∨ ret = 0x2eea) (n : Nat) :
    Hoare fork (KnownAny (codeWith imm) message 0x2478
      (w n :: w pos :: w len :: w 132 :: w ret :: tail) size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message ret (w n :: tail) size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 50) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  validator_until 9342
  rcases hr with rfl | rfl <;> validator_step <;> exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The nonzero tag goes through a mask, a comparison and a short-circuit branch.
theorem unknownLength (hf : .shapella ≤ fork) {k : Nat} (hk : k < 256)
    (hu : 1 < k) (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x309e (kindStack k len pos ret tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2478
        (0 :: w pos :: w len :: w 132 :: w ret :: tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hn : sub 0 (w k) ≠ 0 := by
    simp [sub]
    intro he
    have := congrArg BitVec.toNat he
    rw [w_toNat (by omega : k < 2 ^ 256)] at this
    change k = 0 at this
    omega
  unfold kindStack
  validator_until 9336
  cnorm [and_255 hk]
  parse_until 9336
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- A key needs a tag and both bytes of the first length before the slice.
set_option maxHeartbeats 300000 in
theorem keyHeader (hf : .shapella ≤ fork) (hl : len < 2 ^ 61)
    (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x309e (kindStack 1 len pos ret tail)
      size facts state substate .empty)
      (fun e => (if pos + 3 ≤ len then KnownAny (codeWith imm) message 0x30e2
        (kindStack 1 len pos ret tail) size facts state substate .empty
        else KnownAny (codeWith imm) message 0x2478 (0 :: w pos :: w len :: w 132 :: w ret :: tail)
          size facts state substate .empty) e ∨ Failed e) := by
  unfold kindStack
  by_cases hp : pos + 3 ≤ len <;> simp only [hp, ite_true, ite_false]
  · refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro g hg
    parse_until 12514
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro g hg
    parse_until 9336
    exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
