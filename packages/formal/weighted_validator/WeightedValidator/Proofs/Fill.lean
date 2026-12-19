import WeightedValidator.Proofs.Count
import BytecodeLogic.Writes
import BytecodeLogic.Copies

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {len count : Nat} {tail : List U256}

def fillStackAt (base off : Nat) (ret : U256) (len count pos i : Nat) (tail : List U256) :=
  w i :: w pos :: w count :: w base :: w len :: w off :: ret :: tail

abbrev fillStack := fillStackAt 384 132 0x29c8#256

def arrayFacts (count : Nat) :=
  [(64, wordBytes (w (416 + 32 * count))), (384, wordBytes (w count))]

-- The count check, allocation and pointer update precede the zero fill.
theorem allocateHead (hc : 0 < count) (hb : count < 2 ^ 61) (ht : tail.length ≤ 37) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e8d (countStack len len count tail)
      384 [(64, wordBytes 384#256)] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2ecb
        (416#256 :: w message.data.size :: w (32 * count) :: w (32 * count) :: 416#256 ::
          w count :: 384#256 :: countStack len len count tail)
        416 (arrayFacts count) state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hm : mul 32#256 (w count) = w (32 * count) := (BitVec.ofNat_mul ..).symm
  simp only [countStack, countStackAt, List.cons_append, List.nil_append, arrayFacts]
  parse_until 11979
  have hm' : mul (w count) 32#256 = w (32 * count) := by
    rw [Nat.mul_comm]
    exact (BitVec.ofNat_mul ..).symm
  cnorm [hm, hm', ← Nat.add_assoc]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The copy from the end of calldata grows memory through the last array element. -/
theorem allocateCopy (hf : .shapella ≤ fork) (hc : 0 < count) (hb : count < 2 ^ 61)
    (hd : message.data.size < 2 ^ 256) (ht : tail.length ≤ 37) :
    Hoare fork (KnownAny (codeWith imm) message 0x2ecb
      (416#256 :: w message.data.size :: w (32 * count) :: w (32 * count) :: 416#256 ::
        w count :: 384#256 :: countStack len len count tail)
      416 (arrayFacts count) state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2ed7 (fillStack len count 0 0 tail)
        (memSize 416 (416 + 32 * count)) (arrayFacts count) state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 100 + 3 * wordCount (32 * count) + growth 416 (416 + 32 * count))
    (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  refine Triple.seq (calldatacopy_wGA (start := 416) (len := 32 * count) (by omega)
    (by decide) hd (by omega) ?_ ?_ (by omega)) ?_
  · validator_code
  · validator_code
  simp only [countStack, countStackAt, List.cons_append, List.nil_append, arrayFacts, fillStack, fillStackAt]
  ekeep
  simp only [wordCount, ceil32, WORD_BYTES] at hg ⊢
  validator_until 11991
  exact Triple.of_imp fun _ h => ⟨_, h.mono (by simp)⟩

variable {facts : List (Nat × ByteArray)} {pos i n : Nat}

variable {base off size : Nat} {ret : U256}

theorem fillCall (hi : i < count) (hb : count < 2 ^ 61) (ht : tail.length ≤ 37) :
    Hoare fork (KnownAny (codeWith imm) message 0x2ed7 (fillStackAt base off ret len count pos i tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x3071
        (w pos :: w len :: w off :: w 0x2eea :: fillStackAt base off ret len count pos i tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold fillStackAt
  parse_until 12401
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The checked addition, array bounds check and address computation lead to MSTORE.
theorem fillIndex (hbase : base < 2 ^ 64) (hi : i < count) (hb : count < 2 ^ 61) (hp : pos + n ≤ len)
    (hl : len < 2 ^ 61) (ht : tail.length ≤ 37) (hc : (base, wordBytes (w count)) ∈ facts) :
    Hoare fork (KnownAny (codeWith imm) message 0x2eea (w n :: fillStackAt base off ret len count pos i tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2f14
        (w (base + 32 + 32 * i) :: w (pos + n) :: fillStackAt base off ret len count (pos + n) i tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 300) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold fillStackAt
  parse_until 12027
  refine Triple.seq (mload_wGA (word := w count) (by omega) ?_ ?_ hc (by omega)) ?_
  · validator_code
  · validator_code
  simp only [Nat.reduceAdd]
  parse_until 12052
  have hm : mul 32#256 (w i) = w (32 * i) := (BitVec.ofNat_mul ..).symm
  have hm' : mul (w i) 32#256 = w (32 * i) := by
    rw [Nat.mul_comm]
    exact (BitVec.ofNat_mul ..).symm
  cnorm [hm, hm', Nat.add_comm n pos]
  rw [show 32 * i + base + 32 = base + (32 + 32 * i) by omega]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem fillStore (hbase : base < 2 ^ 64) (hs : base + 32 + 32 * count ≤ size) (hi : i < count) (hb : count < 2 ^ 61) (ht : tail.length ≤ 37)
    (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ base + 32 + 32 * i) :
    Hoare fork (KnownAny (codeWith imm) message 0x2f14
      (w (base + 32 + 32 * i) :: w pos :: fillStackAt base off ret len count pos i tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2ed7 (fillStackAt base off ret len count pos (i + 1) tail)
        size ((base + 32 + 32 * i, wordBytes (w pos)) :: facts)
        state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 50) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hw := w_toNat (show base + 32 + 32 * i < 2 ^ 256 by omega)
  refine Triple.seq (mstore_inGA ?_ ?_ (by rw [hw]; omega) (by omega)) ?_
  · validator_code
  · validator_code
  rw [hw, keep_all_apart (fun q h => .inl (hm q h))]
  simp only [fillStackAt, Nat.reduceAdd]
  validator_until 11991
  cnorm [Nat.add_comm 1 i]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

def verifyStack (message : Message fork) (len count : Nat) (bound hash sender threshold : U256) :=
  [0, 0, 0, 0, w count, 384#256, 0, threshold, w len, w 132, bound, message.caller.toU256,
   0, 0x223b#256, bound, threshold, 0, w len, w 132, hash, sender, w 0x435, w 0xf551e2ee]

-- The loop exit returns the array, loads its count and starts _verifySorted's loop.
theorem fillDone (hf : .shapella ≤ fork) (hp : 0 < count) (hb : count < 2 ^ 61)
    (hc : (384, wordBytes (w count)) ∈ facts) (bound hash sender threshold : U256) :
    Hoare fork (KnownAny (codeWith imm) message 0x2ed7
      (fillStack len count len count (parseTail message len bound hash sender threshold))
      (memSize 416 (416 + 32 * count)) facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x29e4
        (verifyStack message len count bound hash sender threshold)
        (memSize 416 (416 + 32 * count)) facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hn : sub 0 (w count) ≠ 0 := by
    simp [sub]
    intro he
    have := congrArg BitVec.toNat he
    rw [w_toNat (by omega : count < 2 ^ 256)] at this
    change count = 0 at this
    omega
  unfold fillStack fillStackAt parseTail verifyStack
  parse_until 10698
  refine Triple.seq (mload_knownGA (word := w count) ?_ ?_ hc (by omega)) ?_
  · validator_code
  · validator_code
  simp only [Nat.reduceAdd]
  validator_until 10724
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
