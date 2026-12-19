import WeightedValidator.Proofs.OpMerkleBounds
import WeightedValidator.Proofs.OpMerklePair
import WeightedValidator.Proofs.SignerEntry

namespace WeightedValidator
open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size len pos off next p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {leaf node root offset ret sibling digest : U256}

private def nodes (sig : ByteArray) (pos leaf i : Nat) :=
  (List.range i).foldl (fun n j => merklePair n (beAt sig (pos + j * 32) 32)) leaf

private theorem nodes_lt (sig : ByteArray) (pos : Nat) (leaf : U256) (i : Nat) :
    nodes sig pos leaf.toNat i < 2 ^ 256 := by
  cases i with
  | zero => exact leaf.isLt
  | succ i =>
    simp only [nodes, List.range_succ, List.foldl_append, List.foldl_cons, List.foldl_nil, merklePair]
    exact BitVec.isLt _

/-- After i siblings the cursor and allocation have advanced by 32 and 96 bytes per
sibling respectively. The node is the fold of exactly that prefix. -/
theorem opMerkleFold {sig : ByteArray} (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (loc : SignatureAt message.data sig off) (hl : sig.size < 2 ^ 61)
    (hn : next ≤ sig.size) (hp : 128 ≤ p) (hi : p ≤ size) (hu : size ≤ 2 ^ 62)
    (i : Nat) (fit : pos + i * 32 ≤ next) (hb : p + i * 96 < 2 ^ 61) :
    Hoare fork (KnownAny (codeWith imm) message 0x2d7d
      (merkleStack pos leaf next root leaf offset sig.size off ret tail)
      size [(64, wordBytes (w p))] state substate rd)
      (fun e => (∃ sz, p + i * 96 ≤ sz ∧ sz ≤ 2 ^ 62 ∧
        KnownAny (codeWith imm) message 0x2d7d
          (merkleStack (pos + i * 32) (w (nodes sig pos leaf.toNat i)) next root leaf offset
            sig.size off ret tail)
          sz [(64, wordBytes (w (p + i * 96)))] state substate rd e) ∨ Failed e) := by
  induction i with
  | zero =>
    simp only [nodes, List.range_zero, List.foldl_nil, Nat.zero_mul, Nat.add_zero,
      show w leaf.toNat = leaf by simp [w]]
    exact fun e h => ⟨e, .refl _, .inl ⟨size, hi, hu, h⟩⟩
  | succ i ih =>
    refine Hoare.any_seq (ih (by omega) (by omega)) ?_
    rintro e ⟨sz, _, bound, frame⟩
    have read := opMerkleRead (message := message) (imm := imm) (state := state) (substate := substate)
      (pos := pos + i * 32) (next := next) hf ht hl loc.small (by omega) hn
      (node := w (nodes sig pos leaf.toNat i)) (root := root) (leaf := leaf)
      (offset := offset) (ret := ret) (size := sz) (rd := rd)
      (facts := [(64, wordBytes (w (p + i * 96)))])
    rw [loc.read _ _ (by omega)] at read
    refine Hoare.any_seq read (Hoare.any_seq (opMerklePair (by simp; omega)
      (by omega) (by omega) bound) ?_) e frame
    rintro mid ⟨t, low, high, hashed⟩
    rw [w_toNat (nodes_lt sig pos leaf i), w_toNat (beAt32_lt ..)] at hashed
    obtain ⟨last, steps, result | fail⟩ := opMerkleAdvance ht (by omega) mid hashed
    · refine ⟨last, steps, .inl ⟨t, by omega, high, ?_⟩⟩
      rw [show pos + (i + 1) * 32 = pos + i * 32 + 32 by omega,
          show p + (i + 1) * 96 = p + i * 96 + 96 by omega]
      simp only [nodes, List.range_succ, List.foldl_append, List.foldl_cons, List.foldl_nil]
      exact result
    · exact ⟨last, steps, .inr fail⟩

/-- A successful _merkleRoot returns the declared root and the exact offset after
the counted siblings. A refusal may also return the root and offset on mismatch. -/
theorem opMerkleRoot {sig : ByteArray} (hf : .shapella ≤ fork) (ht : tail.length ≤ 30)
    (loc : SignatureAt message.data sig off) (hl : sig.size < 2 ^ 61)
    (hpos : pos < 2 ^ 61) (hp : 128 ≤ p) (hb : p < 2 ^ 60) (hi : p ≤ size)
    (hu : size ≤ 2 ^ 62)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    Hoare fork (KnownAny (codeWith imm) message 0x2ccb
      (leaf :: w pos :: w sig.size :: w off :: ret :: tail)
      size [(64, wordBytes (w p))] state substate rd)
      (fun e => (∃ (ok : Bool) (root next q sz : Nat), p ≤ q ∧ q ≤ p + 255 * 96 ∧
        q ≤ sz ∧ sz ≤ 2 ^ 62 ∧ (ok = true → merkleProof sig pos leaf.toNat root next) ∧
        KnownAny (codeWith imm) message ret.toNat
          (w next :: w root :: w (if ok then 1 else 0) :: tail)
          sz [(64, wordBytes (w q))] state substate rd e) ∨ Failed e) := by
  refine Hoare.any_seq (opMerkleHeader hf ht hl hpos hj) ?_
  by_cases header : pos + 33 ≤ sig.size
  case neg =>
    rw [ite_eq_right header]
    exact fun e h => ⟨e, .refl _, .inl ⟨false, 0, 0, p, size, by omega, by omega, hi, hu,
      by simp, h⟩⟩
  rw [ite_eq_left header]
  let count := (byteAtOrZero sig (pos + 32)).toNat
  have hc : count < 256 := UInt8.toNat_lt _
  let stop := pos + 33 + count * 32
  have bound : stop < 2 ^ 62 := by unfold stop; omega
  refine Hoare.any_seq (opMerkleFields hf ht loc hl header)
    (Hoare.any_seq (opMerkleNext ht hc hl header)
      (Hoare.any_seq (opMerkleGuard hf ht hl header bound hj) ?_))
  by_cases fit : stop ≤ sig.size
  case neg =>
    rw [ite_eq_right fit]
    exact fun e h => ⟨e, .refl _, .inl ⟨false, 0, 0, p, size, by omega, by omega, hi, hu,
      by simp, h⟩⟩
  rw [ite_eq_left fit]
  refine Hoare.any_seq (opMerkleFold hf ht loc hl fit hp hi hu count (Nat.le_refl _) (by omega)) ?_
  rintro e ⟨sz, low, high, last⟩
  refine Hoare.any_seq (opMerkleExit ht (by omega : stop < 2 ^ 61) hj) ?_ e last
  intro out result
  let root := beAt sig pos 32
  let node := nodes sig (pos + 33) leaf.toNat count
  have hn : node < 2 ^ 256 := nodes_lt ..
  have hr : root < 2 ^ 256 := beAt32_lt ..
  by_cases eq : w node = w root
  · rw [ite_eq_left eq] at result
    have same := congrArg BitVec.toNat eq
    rw [w_toNat hn, w_toNat hr] at same
    exact ⟨out, .refl _, .inl ⟨true, root, stop, p + count * 96, sz, by omega, by omega,
      low, high, fun _ => ⟨rfl, rfl, fit, same⟩, result⟩⟩
  · rw [ite_eq_right eq] at result
    exact ⟨out, .refl _, .inl ⟨false, root, stop, p + count * 96, sz, by omega, by omega,
      low, high, by simp, result⟩⟩

end WeightedValidator
