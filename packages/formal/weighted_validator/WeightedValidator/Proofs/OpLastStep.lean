import WeightedValidator.Proofs.OpCheckedLast
import WeightedValidator.Proofs.OpLastWeight

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

/-- From the final recovery result to the Boolean return. A failed recovery or a
zero weight refuses. Acceptance establishes the last constructor of OpChecked. -/
theorem opLastStep {dest : U256} {imm : Immutables} {fork : Fork} {message : Message fork}
    {state initial : State.TransactionState} {substate : Substate} {size base : Nat}
    {facts : List (Nat × ByteArray)} {rd sig : ByteArray} {tail : List U256}
    {xs : List Approval} {ends ids : List Nat} {last : Approval}
    {prev old value len start final proposal : U256} {answers : Nat → ByteArray → Bool}
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 26)
    (jump : isValidJumpDest (validJumpDestinations (codeWith imm)) dest.toNat = true) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 64 ≤ q.1) (reads : ReadsAs state initial)
    (parsed : Ends sig 0 xs ends) (count : ends.length = ids.length + 1)
    (hl : sig.size < 2 ^ 61) (hb : base ≤ 65536)
    (answer : value = 0 ∨ value.toNat % 2 ^ 160 = signerId final.toNat last ∧
      confirmed answers final.toNat last) :
    let ptr := base + 32 + 32 * ends.length
    let cfg := installed initial message.currentTarget message.caller
    let total := (ids.map cfg.weight).sum
    (ptr, wordBytes (w ids.length)) ∈ facts →
    (∀ j (h : j < ids.length), ids[j] < 2 ^ 160 ∧
      (ptr + 32 + 32 * j, wordBytes (w ids[j])) ∈ facts) →
    Hoare fork (KnownAny (codeWith imm) message 0x273b
      (value :: opLastStack (w ptr) prev old (w total) (w base) (w cfg.threshold)
        len start final proposal message.caller.toU256 (dest :: tail))
      size facts state substate rd)
      (fun e => (∃ st ss, ∃ ok : Bool, ReadsAs st initial ∧
        (ok = true → OpChecked answers cfg proposal.toNat final.toNat
          ids (prev.toNat % 2 ^ 160) total [last]) ∧ KnownAny (codeWith imm) message dest.toNat
          (w (if ok then 1 else 0) :: tail) size facts st ss rd e) ∨ Failed e) := by
  intro ptr cfg total hc entries
  refine Hoare.any_seq (opLastId hf ht jump) ?_
  intro e test
  split at test
  · exact ⟨e, .refl _, .inl ⟨state, substate, false, reads, by simp, test⟩⟩
  rename_i nonzero
  rcases answer with rfl | ⟨id, verified⟩
  · simp at nonzero
  obtain ⟨a, ha, ⟨st, ss, same, result⟩ | fail⟩ := opLastWeight hf hs hm ht jump e test
  case inr => exact ⟨a, ha, .inr fail⟩
  have eq : (installed state message.currentTarget message.caller).weight (value.toNat % 2 ^ 160) =
      cfg.weight (signerId final.toNat last) := by
    simp only [cfg, installed, id, (reads.1 message.currentTarget (by simp)).2.1]
  rw [eq] at result
  split at result
  · exact ⟨a, ha, .inl ⟨st, ss, false, same.trans reads, by simp, result⟩⟩
  rename_i hw
  have positive : 0 < signerId final.toNat last := by omega
  obtain ⟨z, steps, ⟨ok, check, done⟩ | fail⟩ :=
    opCheckedLast (imm := imm) (initial := initial) (message := message) (ret := dest)
      hf ht parsed count hl hb jump id positive verified
      (Nat.pos_of_ne_zero hw) hc entries a result
  · exact ⟨z, ha.trans steps, .inl ⟨st, ss, ok, same.trans reads, check, done⟩⟩
  · exact ⟨z, ha.trans steps, .inr fail⟩

end WeightedValidator
