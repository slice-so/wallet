import WeightedValidator.Proofs.KeySigner
import BytecodeLogic.Layout
import BytecodeLogic.RecoverBytes

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size pos sender hash len n p : Nat} {facts : List (Nat × ByteArray)}
  {rd sig : ByteArray} {tail : List U256} {digest : U256}

/-- A slice inside the signature is the same slice at its ABI offset. -/
theorem signatureSlice (hd : message.data = messageCalldata sender hash sig)
    (hp : pos + n ≤ sig.size) :
    132 + pos + n ≤ message.data.size ∧
    slice message.data (132 + pos) (132 + pos + n) = slice sig pos (pos + n) := by
  have fit : 132 + pos + n ≤ message.data.size := by
    rw [hd]
    simp only [messageCalldata, ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
    have := le_padded sig.size
    omega
  refine ⟨fit, EthLib.Base.eq_of_byteAtOrZero (by
    rw [Recovery.size_slice fit, Recovery.size_slice hp]; omega) ?_⟩
  intro j
  rw [slice, slice, EthLib.Base.byteAtOrZero_extract, EthLib.Base.byteAtOrZero_extract]
  by_cases hj : j < n
  · simp only [show 132 + pos + j < min (132 + pos + n) message.data.size by omega,
      show pos + j < min (pos + n) sig.size by omega, ite_true]
    apply UInt8.toNat_inj.mp
    rw [← beAt_one, ← beAt_one, hd, Nat.add_assoc, signatureRead (by omega)]
  · simp only [show ¬ 132 + pos + j < min (132 + pos + n) message.data.size by omega,
      show ¬ pos + j < min (pos + n) sig.size by omega, ite_false]

/-- _approvalSigner copies the signer bytes after the array and clears the following word. -/
theorem keyCopy (hf : .shapella ≤ fork)
    (hd : message.data = messageCalldata sender hash sig)
    (hl : sig.size < 2 ^ 61) (hs : pos + 3 + n ≤ sig.size)
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ p)
    (hi : p ≤ size) (ht : tail.length ≤ 65) :
    let bytes := slice sig (pos + 3) (pos + 3 + n)
    Hoare fork (KnownAny CODE message 0x3230 (w n :: w (135 + pos) :: tail)
      size ((64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x323e (w (p + n) :: tail)
        (memSize (memSize size (p + n)) (p + n + 32))
        ((p, bytes) :: (64, wordBytes (w p)) :: facts) state substate rd e ∨ Failed e) := by
  intro bytes
  have hn : bytes.size = n := by unfold bytes; rw [Recovery.size_slice hs]; omega
  obtain ⟨fit, eq⟩ := signatureSlice hd hs
  rw [show 132 + (pos + 3) = 135 + pos by omega] at fit eq
  have below : ∀ q ∈ (64, wordBytes (w p)) :: facts, q.1 + q.2.size ≤ p := by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · simp [size_wordBytes]; omega
    · exact hm q old
  refine any_of (cost := 200 + 3 * wordCount n + growth size (p + n) +
    growth (memSize size (p + n)) (p + n + 32)) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  parse_until 14822
  rw [← hn]
  refine Triple.seq (append_calldataGA (bytes := bytes) (by omega) (by omega) (by omega)
    hi below (by rw [hn]; exact fit) (by rw [hn]; exact eq)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [hn]; omega)) ?_
  rw [hn]
  simp only [Nat.reduceAdd]
  generalize he : g - 40 - (3 + 3 * wordCount n + growth size (p + n)) = remaining
  have gas : 150 + growth (memSize size (p + n)) (p + n + 32) ≤ remaining := by omega
  parse_until 14828
  cnorm [Nat.add_comm n p]
  refine Triple.seq (mstore_wGA (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega)) ?_
  rw [keep_all_apart (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact .inl (by simp [hn])
    · exact .inl (by have := below q old; omega))]
  simp only [Nat.reduceAdd]
  generalize he2 : remaining - 14 - (3 + growth (memSize size (p + n)) (p + n + 32)) = last
  have lastGas : 100 ≤ last := by omega
  parse_until 12862
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq => List.mem_cons_of_mem _ hq⟩

/-- The hash in _approvalSigner covers exactly the signer bytes, excluding the cleared word.
The weight guard receives the full hash and masks it to an address. -/
theorem keyHash (hf : .shapella ≤ fork) (hb : p < 2 ^ 64) (hn : n < 65536)
    (ht : tail.length ≤ 50) {bytes : ByteArray} (hs : bytes.size = n) :
    Hoare fork (KnownAny CODE message 0x323e
      (w (p + n) :: w (3 + n) :: signerStack pos len digest tail)
      size ((p, bytes) :: (64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x2faa
        (1 :: 0 :: keccak bytes :: w len :: w (132 + pos) :: digest :: tail)
        size ((64, wordBytes (w p)) :: facts) state substate rd e ∨ Failed e) := by
  refine any_of (cost := 250 + keccak256Cost (w n)) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold signerStack
  parse_until 12865
  refine Triple.seq (mload_knownGA (word := w p)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (List.mem_cons_of_mem _ (List.mem_cons_self ..)) (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 12871
  cnorm [Nat.add_sub_cancel_left]
  refine Triple.seq (keccak256_knownGA (bytes := bytes)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
    (by rw [w_toNat (by omega)]; exact hs) (by omega)) ?_
  simp only [Nat.reduceAdd]
  generalize he : g - 22 - keccak256Cost (w n) = remaining
  have gas : 200 ≤ remaining := by omega
  parse_until 12202
  exact Triple.of_imp fun _ h => ⟨_, h.mono fun _ hq => List.mem_cons_of_mem _ hq⟩

end WeightedValidator
