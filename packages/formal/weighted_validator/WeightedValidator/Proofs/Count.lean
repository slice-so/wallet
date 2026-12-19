import WeightedValidator.Proofs.Parse

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {sig : ByteArray}

macro "parse_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | validator_step | (cnorm []; validator_step)))

/-- The first loop in _approvalEnds keeps its cursor and count above the array placeholder. -/
def countStackAt (off : Nat) (ret : U256) (len pos count : Nat) (tail : List U256) :=
  [w pos, w count, w 96, w len, w off, ret] ++ tail

abbrev countStack := countStackAt 132 0x29c8#256

variable {off size : Nat} {ret : U256} {facts : List (Nat × ByteArray)}

theorem countCall (hf : .shapella ≤ fork) {len pos count : Nat}
    (hp : pos < len) (hl : len < 2 ^ 61) (tail : List U256) (ht : tail.length ≤ 37) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e38 (countStackAt off ret len pos count tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x3071
        ([w pos, w len, w off, w 0x2e4c, 0] ++ countStackAt off ret len pos count tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  simp only [countStackAt, List.cons_append, List.nil_append]
  parse_until 12401
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The two checked arithmetic helpers and the return to the loop head run together.
set_option maxHeartbeats 600000 in
theorem countAdvance (hf : .shapella ≤ fork) {len pos count n : Nat}
    (hn : 0 < n) (hp : pos + n ≤ len) (hc : count ≤ pos) (hl : len < 2 ^ 61)
    (tail : List U256) (ht : tail.length ≤ 37) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e4c
      ([w n, 0] ++ countStackAt off ret len pos count tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2e38 (countStackAt off ret len (pos + n) (count + 1) tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 300) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hn' : sub 0 (w n) ≠ 0 := by
    simp [sub]
    intro he
    have := congrArg BitVec.toNat he
    rw [w_toNat (by omega : n < 2 ^ 256)] at this
    change n = 0 at this
    omega
  simp only [countStackAt, List.cons_append, List.nil_append]
  have hinc : sub (w count) 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff#256 ≠ 0 := by
    simp [sub]
    intro he
    have hh := congrArg BitVec.toNat he
    rw [BitVec.toNat_sub, w_toNat (by omega : count < 2 ^ 256)] at hh
    simp only [BitVec.toNat_ofNat, Nat.reducePow, Nat.reduceMod] at hh
    omega
  parse_until 11832
  cnorm [Nat.add_comm n pos, Nat.add_comm 1 count]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem countStart (hf : .shapella ≤ fork) (len : Nat)
    (tail : List U256) (ht : tail.length ≤ 37) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e33 (w len :: w off :: ret :: tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2e38 (countStackAt off ret len 0 0 tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 20) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  validator_until 11832
  exact Triple.of_imp fun _ h => ⟨_, h⟩

theorem countDone {len count : Nat} (hl : len < 2 ^ 61)
    (tail : List U256) (ht : tail.length ≤ 37) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e38 (countStackAt off ret len len count tail)
      size facts state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x2e8d (countStackAt off ret len len count tail)
        size facts state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 50) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  simp only [countStackAt, List.cons_append, List.nil_append]
  parse_until 11917
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The zero length branch allocates an empty array and unwinds both internal calls.
set_option maxHeartbeats 600000 in
theorem countReject (hf : .shapella ≤ fork) (len pos count : Nat)
    (bound hash sender threshold : U256) :
    Hoare fork (KnownAny (codeWith imm) message 0x2e4c
      (0 :: 0 :: countStack len pos count
        [0, 0, threshold, w len, w 132, bound, message.caller.toU256,
         0, 0x223b#256, bound, threshold, 0, w len, w 132, hash, sender, w 0x435, w 0xf551e2ee])
      384 [(64, wordBytes 384#256)] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x223b
        [0, bound, threshold, 0, w len, w 132, hash, sender, w 0x435, w 0xf551e2ee]
        416 [(64, wordBytes 416#256)] state substate .empty e ∨ Failed e) := by
  refine any_of (cost := 400) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  simp only [countStack, countStackAt, List.cons_append, List.nil_append]
  validator_until 8763
  exact Triple.of_imp fun _ h => ⟨_, h.mono (by simp)⟩

/-- Each entry of the ends array is the next position of the corresponding approval. -/
inductive Ends (data : ByteArray) : Nat → List Approval → List Nat → Prop where
  | done : Ends data data.size [] []
  | more {pos next a rest ends} : nextApproval data pos = some (a, next) →
      pos + 26 ≤ next → Ends data next rest ends →
      Ends data pos (a :: rest) (next :: ends)

theorem Ends.spec {pos : Nat} {xs : List Approval} {ends : List Nat}
    (h : Ends sig pos xs ends) :
    Parsed sig pos xs ∧ xs.length = ends.length ∧ pos + 26 * ends.length ≤ sig.size := by
  induction h with
  | done => exact ⟨.done, rfl, by simp⟩
  | more ha _ _ ih =>
    refine ⟨.more ha ih.1, by simp [ih.2.1], ?_⟩
    rw [List.length_cons]
    omega

def parseTail (message : Message fork) (len : Nat) (bound hash sender threshold : U256) :=
  [0, 0, threshold, w len, w 132, bound, message.caller.toU256,
   0, 0x223b#256, bound, threshold, 0, w len, w 132, hash, sender, w 0x435, w 0xf551e2ee]

/-- A positive length accounts for exactly one approval. Zero takes the refusal exit. -/
def LengthResult (sig : ByteArray) (pos n : Nat) : Prop :=
  (n = 0 ∧ nextApproval sig pos = none) ∨ (26 ≤ n ∧ pos + n ≤ sig.size ∧ ∃ a, nextApproval sig pos = some (a, pos + n))

end WeightedValidator
