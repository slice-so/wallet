import WeightedValidator.Proofs.OpAllocate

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

/-- The minimum encoded approval size bounds both arrays and every accumulated weight. -/
theorem opArrayBounds {sig : ByteArray} {xs : List Approval} {ends : List Nat}
    (parsed : Ends sig 0 xs ends) (count : ends.length = n + 1)
    (hl : sig.size < 2 ^ 61) (hb : base ≤ 65536) :
    n < 2 ^ 61 ∧ base + 32 + 32 * (n + 1) + 32 + 32 * n < 2 ^ 63 ∧
      (n + 1) * 2 ^ 24 < 2 ^ 256 := by
  have := parsed.spec.2.2
  omega

/-- After a complete nonempty parse, allocate one signer slot per prior approval and
enter the loop with index, previous signer, recovered signer and total all zero. -/
theorem opAllocateSigners {sig : ByteArray} {xs : List Approval} {ends : List Nat}
    (hf : .shapella ≤ fork) (ht : tail.length ≤ 31)
    (parsed : Ends sig 0 xs ends) (count : ends.length = n + 1)
    (hl : sig.size < 2 ^ 61) (hd : message.data.size < 2 ^ 61)
    (lo : 128 ≤ base) (hb : base ≤ 65536)
    (hc : (base, wordBytes (w ends.length)) ∈ facts)
    (hm : ∀ q ∈ facts, 128 ≤ q.1 ∧ q.1 + q.2.size ≤ base + 32 + 32 * ends.length) :
    let ptr := base + 32 + 32 * ends.length
    let free := ptr + 32 + 32 * n
    Hoare fork (KnownAny (codeWith imm) message 0x2588 (w base :: 0 :: 0 :: tail)
      size ((64, wordBytes (w ptr)) :: facts) state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x25f7
        (0 :: w ptr :: 0 :: 0 :: 0 :: w base :: 0 :: tail)
        (memSize (memSize size (ptr + 32)) free)
        ((64, wordBytes (w free)) :: (ptr, wordBytes (w n)) :: facts)
        state substate rd e ∨ Failed e) := by
  intro ptr free
  obtain ⟨hn, upper, -⟩ := opArrayBounds parsed count hl hb
  have hp : 128 ≤ ptr := by unfold ptr; omega
  have fit : ptr < 2 ^ 64 := by unfold ptr; omega
  rw [count] at hc
  refine Hoare.any_seq (opPriorCount (n := n) hf (by omega) (by omega) hn
    (List.mem_cons_of_mem _ hc)) ?_
  refine Hoare.any_seq (opSignerHead (by simp; omega) hp fit ?_) ?_
  · intro q hq
    have := hm q hq
    exact ⟨by omega, this.2⟩
  refine opSignerCopy hf (by simp; omega) fit hn (le_memSize' ..) (by omega) ?_
  intro q hq
  rcases List.mem_cons.mp hq with rfl | rest
  · simp only [size_wordBytes]; omega
  rcases List.mem_cons.mp rest with rfl | old
  · simp only [size_wordBytes]; omega
  have h : q.1 + q.2.size ≤ ptr := (hm q old).2
  omega

end WeightedValidator
