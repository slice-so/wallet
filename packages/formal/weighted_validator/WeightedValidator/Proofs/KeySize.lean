import WeightedValidator.Proofs.Kind

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size : Nat} {facts : List (Nat × ByteArray)}
  {sig : ByteArray} {pos ret off : Nat} {tail : List U256}

-- Both checked offsets, the slice helper and the bytes2 mask precede the shift.
set_option maxHeartbeats 1000000 in
theorem signerLength (hf : .shapella ≤ fork)
    (ho : off < 2 ^ 61)
    (hd : ∀ j k, j + k ≤ sig.size → beAt message.data (off + j) k = beAt sig j k)
    (hp : pos + 3 ≤ sig.size) (hl : sig.size < 2 ^ 61) (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x30e2 (kindStack off 1 sig.size pos ret tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x3116
        (w (beAt sig (pos + 1) 2) :: 0 :: kindStack off 1 sig.size pos ret tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 600) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hr : beAt message.data (off + (pos + 1)) 2 = beAt sig (pos + 1) 2 := by
    exact hd _ _ (by omega)
  have hb := beAt_lt sig (pos + 1) 2
  unfold kindStack
  parse_until 12566
  cnorm [Nat.add_comm 1 pos, show pos + (1 + off) = off + (pos + 1) by omega, beAt_mask2, hr, mul_pow_div]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

variable {len n m : Nat}

def keyStack (off n len pos ret : Nat) (tail : List U256) :=
  w (n + 5) :: w n :: kindStack off 1 len pos ret tail

-- The two additions use the checked helper before the signer size and fit checks.
set_option maxHeartbeats 320000 in
theorem keyOffset (hf : .shapella ≤ fork) (hn : n < 65536) (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x3116
      (w n :: 0 :: kindStack off 1 len pos ret tail) size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x3131 (keyStack off n len pos ret tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold keyStack kindStack
  parse_until 12593
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The first comparison can skip the second and both failures unwind to the same return.
set_option maxHeartbeats 500000 in
theorem keyFits (hf : .shapella ≤ fork) (hl : len < 2 ^ 61)
    (hn : n < 65536) (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x3131 (keyStack off n len pos ret tail)
      size facts state substate .empty)
      (fun e => (if 20 < n ∧ pos + (n + 5) ≤ len then KnownAny (codeWith imm) message 0x3150
        (keyStack off n len pos ret tail) size facts state substate .empty
        else KnownAny (codeWith imm) message 0x2478 (0 :: w pos :: w len :: w off :: w ret :: tail)
          size facts state substate .empty) e ∨ Failed e) := by
  unfold keyStack kindStack
  by_cases hp : 20 < n ∧ pos + (n + 5) ≤ len
  · rw [ite_eq_left hp]
    refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro g hg
    parse_until 12624
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · rw [ite_eq_right hp]
    refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro g hg
    by_cases h : 20 < n <;> parse_until 9336 <;> exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The second length uses two checked additions, subtraction, slice and bytes2 conversion.
set_option maxHeartbeats 1200000 in
theorem signatureLength (hf : .shapella ≤ fork)
    (ho : off < 2 ^ 61)
    (hd : ∀ j k, j + k ≤ sig.size → beAt message.data (off + j) k = beAt sig j k)
    (hp : pos + (n + 5) ≤ sig.size) (hl : sig.size < 2 ^ 61) (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x3150 (keyStack off n sig.size pos ret tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x3192
        (w (beAt sig (pos + 3 + n) 2) :: 0x3197#256 :: 0 :: keyStack off n sig.size pos ret tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 800) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hr : beAt message.data (off + (pos + (3 + n))) 2 = beAt sig (pos + (3 + n)) 2 := by
    exact hd _ _ (by omega)
  have hb := beAt_lt sig (pos + (3 + n)) 2
  unfold keyStack kindStack
  parse_until 12690
  cnorm [show n + (5 + pos) - 2 + off = off + (pos + (3 + n)) by omega,
    beAt_mask2, hr, mul_pow_div]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The last checked addition and both exits share the cleanup of the key locals.
set_option maxHeartbeats 500000 in
theorem keyEnd (hf : .shapella ≤ fork) (hl : len < 2 ^ 61)
    (hn : n < 65536) (hm : m < 65536) (ht : tail.length ≤ 35) :
    Hoare fork (KnownAny (codeWith imm) message 0x3192
      (w m :: 0x3197#256 :: 0 :: keyStack off n len pos ret tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x31b5
        (w ret :: w (if pos + (n + 5 + m) ≤ len then n + 5 + m else 0) :: tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 300) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold keyStack kindStack
  parse_until 12698
  rw [Nat.add_comm m (n + 5), Nat.add_assoc n 5 m]
  by_cases hp : pos + (n + (5 + m)) ≤ len
  · rw [ite_eq_left hp]
    parse_until 12725
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · rw [ite_eq_right hp]
    parse_until 12725
    exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem keyReturn (hr : ret = 0x2e4c ∨ ret = 0x2eea) (k : Nat) :
    Hoare fork (KnownAny (codeWith imm) message 0x31b5
      (w ret :: w k :: tail) size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message ret (w k :: tail) size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 10) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  rcases hr with rfl | rfl <;> validator_step <;> exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
