import WeightedValidator.Proofs.ApprovalEnds
import WeightedValidator.Proofs.SignerEntry
import BytecodeLogic.Writes

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size : Nat} {facts : List (Nat × ByteArray)} {rd : ByteArray}
  {base offset i count len pos next : Nat} {tail : List U256}

def approvalStack (base offset i len : Nat) (tail : List U256) :=
  w i :: w base :: w len :: w offset :: 0x261e#256 :: tail

def sliceStack (base offset dataSize i len pos : Nat) (tail : List U256) :=
  w pos :: w len :: w offset :: 0 :: w dataSize :: approvalStack base offset i len tail

-- The nonzero branch runs checked subtraction and two array loads before joining the zero branch.
set_option maxHeartbeats 450000 in
/-- _approval starts at zero for the first approval and at the preceding end otherwise. -/
theorem approvalStart (hf : .shapella ≤ fork) (hbase : base < 2 ^ 64) (hi : i < count) (hb : count < 2 ^ 61)
    (ht : tail.length ≤ 50) (hc : (base, wordBytes (w count)) ∈ facts)
    (hp : if i = 0 then pos = 0 else (base + 32 + 32 * (i - 1), wordBytes (w pos)) ∈ facts) :
    Hoare fork (KnownAny (codeWith imm) message 0x2f25 (approvalStack base offset i len tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2f5a (sliceStack base offset message.data.size i len pos tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 300) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold sliceStack approvalStack
  split at hp
  · subst i pos
    parse_until 12122
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · parse_until 12093
    refine Triple.seq (mload_wGA (word := w count) (by omega) ?_ ?_ hc (by omega)) ?_
    · validator_code
    · validator_code
    simp only [Nat.reduceAdd]
    parse_until 12115
    have hm : mul 32#256 (w (i - 1)) = w (32 * (i - 1)) := (BitVec.ofNat_mul ..).symm
    cnorm [hm]
    refine Triple.seq (mload_wGA (word := w pos) (by omega) ?_ ?_ ?_ (by omega)) ?_
    · validator_code
    · validator_code
    · rw [show 32 + 32 * (i - 1) + base = base + 32 + 32 * (i - 1) by omega]; exact hp
    simp only [Nat.reduceAdd]
    parse_until 12122
    exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The array loads, both slice checks and the return jumps normalize in one triple.
set_option maxHeartbeats 450000 in
/-- The current end and the start pass both calldata slice bounds. The shared return
at 0x261e hands their difference and the absolute offset to _recoverSigner. -/
theorem approvalEnd (hf : .shapella ≤ fork) (hbase : base < 2 ^ 64) (hi : i < count) (hb : count < 2 ^ 61)
    (ht : tail.length ≤ 50) (hc : (base, wordBytes (w count)) ∈ facts)
    (hn : (base + 32 + 32 * i, wordBytes (w next)) ∈ facts)
    (hp : pos ≤ next) (he : next ≤ len) (hl : len < 2 ^ 61) :
    Hoare fork (KnownAny (codeWith imm) message 0x2f5a (sliceStack base offset message.data.size i len pos tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2f8f (w (next - pos) :: w (offset + pos) :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 400) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold sliceStack approvalStack
  parse_until 12127
  refine Triple.seq (mload_wGA (word := w count) (by omega) ?_ ?_ hc (by omega)) ?_
  · validator_code
  · validator_code
  simp only [Nat.reduceAdd]
  parse_until 12149
  have hm : mul 32#256 (w i) = w (32 * i) := (BitVec.ofNat_mul ..).symm
  cnorm [hm]
  refine Triple.seq (mload_wGA (word := w next) (by omega) ?_ ?_ ?_ (by omega)) ?_
  · validator_code
  · validator_code
  · rw [show 32 + 32 * i + base = base + 32 + 32 * i by omega]; exact hn
  simp only [Nat.reduceAdd]
  parse_until 12175
  cnorm [Nat.add_comm pos offset]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

variable {sig : ByteArray} {xs : List Approval} {ends : List Nat}

/-- Consecutive offsets in Ends delimit exactly the indexed nextApproval. -/
theorem Ends.lookup (h : Ends sig pos xs ends) (i : Nat) (hi : i < ends.length) :
    let start := (pos :: ends)[i]'(by simp; omega)
    nextApproval sig start = some (xs[i]'(by rw [h.spec.2.1]; exact hi), ends[i]) ∧
      start ≤ ends[i] ∧ ends[i] ≤ sig.size := by
  induction h generalizing i with
  | done => simp at hi
  | more ha step rest ih =>
    cases i with
    | zero =>
      have := rest.spec.2.2
      exact ⟨ha, by simpa using Nat.le_trans (Nat.le_add_right _ _) step, by
        simp only [List.getElem_cons_zero]; omega⟩
    | succ i => exact ih i (by simpa using hi)

/-- _approval and _recoverSigner dispatch the indexed approval of the parse. The
array facts may be part of a larger memory after preceding signer checks. -/
theorem approvalSignerEntry (hf : .shapella ≤ fork) {sender hash : Nat}
    (hd : message.data = messageCalldata sender hash sig) (hl : sig.size < 2 ^ 61)
    (parsed : Ends sig 0 xs ends) (hi : i < ends.length)
    (hc : (384, wordBytes (w ends.length)) ∈ facts)
    (hm : ∀ j (hj : j < ends.length), (416 + 32 * j, wordBytes (w ends[j])) ∈ facts)
    (bound : U256) (ht : tail.length ≤ 49) :
    let start := (0 :: ends)[i]'(by simp; omega)
    Hoare fork (KnownAny (codeWith imm) message 0x2f25 (approvalStack 384 132 i sig.size (bound :: tail))
      size facts state substate rd)
      (fun e => (match xs[i]'(by rw [parsed.spec.2.1]; exact hi) with
        | .wallet _ => KnownAny (codeWith imm) message 0x3364
            (w 65 :: w (133 + start) :: bound :: 0x31f0#256 :: signerStack 132 start 66 bound tail)
            size facts state substate rd
        | .key _ _ => KnownAny (codeWith imm) message 0x31fb
            (signerStack 132 start (ends[i] - start) bound tail) size facts state substate rd) e ∨
        Failed e) := by
  intro start
  have hb : ends.length < 2 ^ 61 := by have := parsed.spec.2.2; omega
  have hp : if i = 0 then start = 0 else
      (416 + 32 * (i - 1), wordBytes (w start)) ∈ facts := by
    unfold start
    cases i with
    | zero => rfl
    | succ j => simpa using hm j (by omega)
  have ht' : (bound :: tail).length ≤ 50 := by simp; omega
  obtain ⟨ha, le, fit⟩ := parsed.lookup i hi
  refine Hoare.any_seq (approvalStart hf (by decide) hi hb ht' hc hp) ?_
  refine Hoare.any_seq (approvalEnd hf (by decide) hi hb ht' hc (hm i hi) le fit hl) ?_
  exact signerEntry hf (messageSignatureAt hd) hl ha bound (by omega)

/-- The locals below the loop index of _verifySorted. -/
def verifyLocals (len count : Nat) (last signer total threshold bound account : U256)
    (tail : List U256) :=
  last :: signer :: total :: w count :: w 384 :: 0 :: threshold :: w len :: w 132 ::
    bound :: account :: 0 :: tail

-- Both call sites run the checked subtraction, twice on the final path.
set_option maxHeartbeats 420000 in
/-- _verifySorted passes the loop index to _approval, dropping it for the final
approval and using the return address of the final signer check in that case. -/
theorem approvalCall (hi : i < count) (hb : count < 2 ^ 61) (ht : tail.length ≤ 30)
    (len : Nat) (last signer total threshold bound account : U256) :
    let locals := verifyLocals len count last signer total threshold bound account tail
    Hoare fork (KnownAny (codeWith imm) message 0x29e4 (w i :: locals) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x2f25
        (approvalStack 384 132 i len (bound :: account :: 0 ::
          (if i < count - 1 then 0x2a08#256 :: w i :: locals else 0x2aee#256 :: locals)))
        size facts state substate rd e ∨ Failed e) := by
  intro locals
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold locals verifyLocals approvalStack
  by_cases h : i < count - 1
  · rw [ite_eq_left h]
    parse_until 12069
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · rw [ite_eq_right h]
    parse_until 12069
    cnorm [show count - 1 = i by omega]
    exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
