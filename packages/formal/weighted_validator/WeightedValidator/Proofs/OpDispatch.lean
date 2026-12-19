import WeightedValidator.Proofs.OpSignature
import WeightedValidator.Proofs.OpHashes

namespace WeightedValidator

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {state : State.TransactionState} {substate : Substate} {size p : Nat}
variable {op : PackedUserOperation} {hash : Nat} {tail : List U256}
  {proposal x final mode config threshold : U256}

-- Each signature access checks the relative offset, the length and the end of the bytes.
set_option maxHeartbeats 700000 in
private theorem decodeSignature {ret : Nat} (hf : .shapella ≤ fork)
    (hd : message.data = opCalldata op hash) (hs : message.data.size < 2 ^ 61)
    (ht : tail.length ≤ 30)
    (hr : ret = 0x1b64 ∨ ret = 0x1b9d ∨ ret = 0x1bf1 ∨ ret = 0x1c28) :
    let offset := opSignatureOffset op
    Hoare fork (KnownAny (codeWith imm) message 0x3ac8
      (w 68 :: w 324 :: w ret :: tail) size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message ret
        (w op.signature.size :: w (100 + offset) :: tail)
        size [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  intro offset
  have hh := opSignature op hash (hd ▸ hs)
  rw [← hd] at hh
  obtain ⟨ho, hl, fit, -⟩ := hh
  change beAt message.data 324 32 = offset at ho
  change beAt message.data (68 + offset) 32 = op.signature.size at hl
  change 100 + offset + op.signature.size ≤ message.data.size at fit
  refine any_of (cost := 350) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 13572
  have limit : w (message.data.size - 68 + (2 ^ 256 - 31)) = w (message.data.size - 99) := by
    apply BitVec.eq_of_toNat_eq
    simp only [w, BitVec.toNat_ofNat]
    omega
  have endCheck : signedGreaterThan (w (100 + offset)) (w (message.data.size - op.signature.size)) = 0 := by
    change signedLessThan (w (message.data.size - op.signature.size)) (w (100 + offset)) = 0
    rw [slt_w (by omega) (by omega), ite_eq_right (by omega)]
  cnorm [ho]
  rw [limit, slt_w (by omega) (by omega), ite_eq_left (by omega)]
  validator_until 13572
  cnorm [Nat.add_comm offset 68, hl]
  validator_until 13572
  cnorm [show 32 + (68 + offset) = 100 + offset by omega, endCheck]
  validator_until 13572
  rcases hr with rfl | rfl | rfl | rfl <;> validator_step <;>
  exact Triple.of_imp fun _ h => ⟨_, h⟩

private theorem tagEqual (b : UInt8) :
    equal (bitwiseAnd (w (255 * 2 ^ 248)) (w (b.toNat * 2 ^ 248))) (w (255 * 2 ^ 248)) =
      (if b = 0xff then 1 else 0) := by
  by_cases hb : b = 0xff
  · subst b; decide
  have bound := b.toNat_lt
  have ne : b.toNat ≠ 255 := fun h => hb (UInt8.toNat_inj.mp h)
  have lt : b.toNat < 255 := by omega
  have low : (255 * 2 ^ 248) &&& (b.toNat * 2 ^ 248) ≤ b.toNat * 2 ^ 248 := Nat.and_le_right
  rw [and_w (by decide) (by omega), equal_w (by omega) (by decide),
    ite_eq_right (by omega), ite_eq_right hb]

private theorem signatureTag (hf : .shapella ≤ fork)
    (hd : message.data = opCalldata op hash) (hs : message.data.size < 2 ^ 61)
    (ht : tail.length ≤ 30) (hn : op.signature.size ≠ 0) :
    let start := 100 + opSignatureOffset op
    Hoare fork (KnownAny (codeWith imm) message 0x1b9d
      (w op.signature.size :: w start :: w (255 * 2 ^ 248) :: tail)
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x1bdb
        ((if byteAtOrZero op.signature 0 = 0xff then 1 else 0) :: tail)
        size [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  intro start
  have hh := opSignature op hash (hd ▸ hs)
  rw [← hd] at hh
  obtain ⟨-, -, fit, bytes⟩ := hh
  change start + op.signature.size ≤ message.data.size at fit
  have read : beAt message.data start 32 / 2 ^ 248 = (byteAtOrZero op.signature 0).toNat := by
    rw [← beAt_one]
    have r := beAt_slice (d := message.data) (p := start) (q := start + op.signature.size)
      (j := 0) (k := 1) (by omega)
    rw [bytes, Nat.add_zero] at r
    rw [r]
    exact beAt_div _ _ 1 31
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  validator_until 7131
  cnorm [read]
  validator_until 7131
  cnorm [read]
  rw [tagEqual]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

private def opLocals (proposal x final mode config threshold : U256) (hash : Nat) :=
  [proposal, x, final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]

private theorem prefixTest (hf : .shapella ≤ fork)
    (hd : message.data = opCalldata op hash) (hs : message.data.size < 2 ^ 61) :
    let rest := opLocals proposal x final mode config threshold hash
    Hoare fork (KnownAny (codeWith imm) message 0x1b64
      (w op.signature.size :: w (100 + opSignatureOffset op) :: rest)
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message 0x1bdb
        ((if byteAtOrZero op.signature 0 = 0xff then 1 else 0) :: rest)
        size [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  intro rest
  have fit := (opSignature op hash (hd ▸ hs)).2.2.1
  rw [← hd] at fit
  by_cases hn : op.signature.size = 0
  · rw [EthLib.Base.byteAtOrZero_of_size_le (by omega), hn, ite_eq_right (by decide)]
    refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
    unfold rest opLocals
    validator_until 7131
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  refine Hoare.any_seq ?_ (signatureTag (tail := rest) hf hd hs (by simp [rest, opLocals]) hn)
  refine Hoare.any_seq ?_ (decodeSignature (ret := 0x1b9d) (tail := w (255 * 2 ^ 248) :: rest)
    hf hd hs (by simp [rest, opLocals]) (.inr (.inl rfl)))
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold rest opLocals
  validator_until 15048
  cnorm [hn]
  validator_until 15048
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- validateUserOp passes the two hashes and the exact signature slice to the selected verifier. -/
theorem operationDispatch (hf : .shapella ≤ fork)
    (hd : message.data = opCalldata op hash) (hs : message.data.size < 2 ^ 61) :
    let rest := [proposal, x, final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
    let start := w (100 + opSignatureOffset op)
    let len := w op.signature.size
    let batch := decide (byteAtOrZero op.signature 0 = 0xff)
    Hoare fork (KnownAny (codeWith imm) message 0x1b54
      [proposal, 0, x, final, mode, config, threshold, 0, w hash, w 68, w 0x108, w 0x97003203]
      size [(64, wordBytes (w p))] state substate .empty)
      (fun e => KnownAny (codeWith imm) message (if batch then 0x247f else 0x256e)
        (if batch then threshold :: final :: proposal :: len :: start :: w 0x1bf9 :: rest
         else threshold :: len :: start :: final :: proposal :: message.caller.toU256 :: 0 ::
           w 0x1c2e :: rest)
        size [(64, wordBytes (w p))] state substate .empty e ∨ Failed e) := by
  intro rest start len batch
  refine Hoare.any_seq (Q := KnownAny (codeWith imm) message 0x1bdb
    ((if batch then 1 else 0) :: rest) size [(64, wordBytes (w p))] state substate .empty) ?_ ?_
  · simp only [batch, decide_eq_true_eq]
    refine Hoare.any_seq ?_ (prefixTest hf hd hs)
    refine Hoare.any_seq ?_ (decodeSignature (ret := 0x1b64) (tail := rest) hf hd hs
      (by simp [rest]) (.inl rfl))
    refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
    validator_until 15048
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  by_cases hb : batch
  · simp only [ite_eq_left hb]
    refine Hoare.any_seq (Q := KnownAny (codeWith imm) message 0x1bf1
      (len :: start :: w 0x1bf9 :: rest) size [(64, wordBytes (w p))] state substate .empty) ?_ ?_
    · refine Hoare.any_seq ?_ (decodeSignature (ret := 0x1bf1) (tail := w 0x1bf9 :: rest)
        hf hd hs (by simp [rest]) (.inr (.inr (.inl rfl))))
      refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
      intro gas hg
      unfold rest
      validator_until 15048
      exact Triple.of_imp fun _ h => ⟨_, h⟩
    refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
    unfold rest
    validator_until 9343
    exact Triple.of_imp fun _ h => ⟨_, h⟩
  · simp only [ite_eq_right hb]
    let args := final :: proposal :: message.caller.toU256 :: 0 :: w 0x1c2e :: rest
    refine Hoare.any_seq (Q := KnownAny (codeWith imm) message 0x1c28
      (len :: start :: args) size [(64, wordBytes (w p))] state substate .empty) ?_ ?_
    · refine Hoare.any_seq ?_ (decodeSignature (ret := 0x1c28) (tail := args)
        hf hd hs (by simp [args, rest]) (.inr (.inr (.inr rfl))))
      refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
      intro gas hg
      unfold args rest
      validator_until 15048
      exact Triple.of_imp fun _ h => ⟨_, h⟩
    refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
    intro gas hg
    unfold args rest
    validator_until 9582
    exact Triple.of_imp fun _ h => ⟨_, h⟩
end WeightedValidator
