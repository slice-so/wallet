import WeightedValidator.Proofs.OpSigners
import WeightedValidator.Proofs.OpApprovals
import WeightedValidator.Proofs.OpThreshold

namespace WeightedValidator

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p : Nat}
  {facts : List (Nat × ByteArray)} {rd : ByteArray} {tail : List U256}
  {base n : Nat}

/-- The prior prefix contributes at most one 24-bit weight per slot. -/
theorem opWeightSum {initial : State.TransactionState} (msg : Message fork) (ids : List Nat) :
    (ids.map (installed initial msg.currentTarget msg.caller).weight).sum ≤ ids.length * 2 ^ 24 := by
  induction ids with
  | nil => simp
  | cons id ids ih =>
    have hw : (installed initial msg.currentTarget msg.caller).weight id < 2 ^ 24 :=
      Nat.mod_lt _ (Nat.two_pow_pos 24)
    rw [List.map_cons, List.sum_cons, List.length_cons]
    omega

/-- At the last positive weight, derive the pointer, count and arithmetic bounds from
the parse and the filled prefix. The accepting branch establishes the last local check. -/
theorem opCheckedLast {initial : State.TransactionState} {sig : ByteArray} {xs : List Approval}
    {ends ids : List Nat} {last : Approval} {prev value len start final proposal ret : U256}
    {answers : Nat → ByteArray → Bool}
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 26)
    (parsed : Ends sig 0 xs ends) (count : ends.length = ids.length + 1)
    (hl : sig.size < 2 ^ 61) (hb : base ≤ 65536)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true)
    (id : value.toNat % 2 ^ 160 = signerId final.toNat last)
    (positive : 0 < signerId final.toNat last) (verified : confirmed answers final.toNat last) :
    let ptr := base + 32 + 32 * ends.length
    let cfg := installed initial message.currentTarget message.caller
    let total := (ids.map cfg.weight).sum
    let weight := cfg.weight (signerId final.toNat last)
    0 < weight →
    (ptr, wordBytes (w ids.length)) ∈ facts →
    (∀ j (h : j < ids.length), ids[j] < 2 ^ 160 ∧
      (ptr + 32 + 32 * j, wordBytes (w ids[j])) ∈ facts) →
    Hoare fork (KnownAny (codeWith imm) message 0x27c1
      (w weight :: w ptr :: prev :: value :: w total :: w base :: 0 :: w cfg.threshold ::
        len :: start :: final :: proposal :: message.caller.toU256 :: 0 :: ret :: tail)
      size facts state substate rd)
      (fun e => (∃ ok : Bool, (ok = true → OpChecked answers cfg proposal.toNat final.toNat
        ids (prev.toNat % 2 ^ 160) total [last]) ∧ KnownAny (codeWith imm) message ret.toNat
          (w (if ok then 1 else 0) :: tail) size facts state substate rd e) ∨ Failed e) := by
  intro ptr cfg total weight hw hc entries
  obtain ⟨hn, upper, fit⟩ := opArrayBounds parsed count hl hb
  have hp : ptr < 2 ^ 64 := by unfold ptr; omega
  have sum : total ≤ ids.length * 2 ^ 24 := opWeightSum message ids
  have small : weight < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
  have bound : cfg.threshold < 2 ^ 24 := Nat.mod_lt _ (Nat.two_pow_pos 24)
  refine Hoare.any_seq (opFinish hf ht hp ids hn hc entries (by omega) (by omega) hj) ?_
  intro e result
  rw [id] at result
  by_cases enough : cfg.threshold ≤ total + (if signerId final.toNat last ∈ ids then 0 else weight)
  · rw [ite_eq_left enough] at result
    exact ⟨e, .refl _, .inl ⟨true, fun _ => .last positive hw verified enough, result⟩⟩
  · rw [ite_eq_right enough] at result
    exact ⟨e, .refl _, .inl ⟨false, by simp, result⟩⟩

end WeightedValidator
