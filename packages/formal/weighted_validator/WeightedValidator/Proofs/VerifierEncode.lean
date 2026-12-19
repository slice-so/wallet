import WeightedValidator.Proofs.KeyArguments

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size p k ko n so : Nat} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {tail : List U256} {digest : U256}

/-- The encoder in _verifiesKey reserves four selector bytes and writes the key offset. -/
theorem verifierHead (hf : .shapella ≤ fork) (hp : 128 ≤ p) (hb : p < 2 ^ 64)
    (ht : tail.length ≤ 65) (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ p) :
    Hoare fork (KnownAny CODE message 0x32d5
      (w n :: w so :: digest :: w k :: w ko :: tail)
      size ((64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x3ccb
        (w ko :: w k :: w (p + 132) :: 0x3d25#256 :: 0 :: w (p + 36) ::
          w n :: w so :: digest :: w k :: w ko :: 0x32e9#256 :: tail)
        (memSize size (p + 68))
        ((p + 36, wordBytes 96#256) :: (64, wordBytes (w p)) :: facts) state substate rd e ∨
        Failed e) := by
  refine any_of (cost := 200 + growth size (p + 68)) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  parse_until 13016
  refine Triple.seq (mload_wGA (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) List.mem_cons_self (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 15638
  cnorm [Nat.add_comm 36 p]
  refine Triple.seq (mstore_wGA (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by simp only [Nat.add_assoc, Nat.reduceAdd]; omega)) ?_
  rw [keep_all_apart (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact .inl (by simp [size_wordBytes]; omega)
    · exact .inl (by have := hm q old; omega))]
  simp only [Nat.add_assoc, Nat.reduceAdd]
  parse_until 15563
  cnorm [show p + 36 + 96 = p + 132 by omega]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

def bytesSize (size p n : Nat) :=
  memSize (memSize (memSize size (p + 32)) (p + 32 + n)) (p + 32 + n + 32)

def bytesFacts (p : Nat) (b : ByteArray) (facts : List (Nat × ByteArray)) :=
  (p + 32 + b.size, zeros (padded b.size - b.size)) :: (p + 32, b) ::
    (p, wordBytes (w b.size)) :: facts

/-- Both dynamic arguments of _verifiesKey use this helper. The zero word after
the copy supplies exactly the padding up to the returned pointer. -/
theorem verifierBytes (hf : .shapella ≤ fork) {b : ByteArray} {ret : U256}
    (hb : p < 2 ^ 65) (ho : so < 2 ^ 64) (hn : b.size < 65536)
    (fit : so + b.size ≤ message.data.size) (eq : slice message.data so (so + b.size) = b)
    (ht : tail.length ≤ 75) (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ p)
    (hj : isValidJumpDest (validJumpDestinations CODE) ret.toNat = true) :
    Hoare fork (KnownAny CODE message 0x3ccb
      (w so :: w b.size :: w p :: ret :: tail) size facts state substate rd)
      (fun e => KnownAny CODE message ret.toNat (w (p + 32 + padded b.size) :: tail)
        (bytesSize size p b.size) (bytesFacts p b facts) state substate rd e ∨ Failed e) := by
  let s := memSize size (p + 32)
  let t := memSize s (p + 32 + b.size)
  refine any_of (cost := 250 + growth size (p + 32) + 3 * wordCount b.size +
    growth s (p + 32 + b.size) + growth t (p + 32 + b.size + 32))
    (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  dsimp only [t, s] at hg
  parse_until 15566
  refine Triple.seq (mstore_wGA (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega)) ?_
  rw [keep_all_apart (fun q hq => .inl (hm q hq))]
  simp only [Nat.reduceAdd]
  parse_until 15573
  cnorm [Nat.add_comm 32 p]
  have below : ∀ q ∈ (p, wordBytes (w b.size)) :: facts, q.1 + q.2.size ≤ p + 32 := by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · simp [size_wordBytes]
    · have := hm q old; omega
  refine Triple.seq (append_calldataGA (by omega) (by omega) (by omega)
    (le_memSize' _ _) below fit eq (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega)) ?_
  simp only [Nat.reduceAdd]
  generalize he : g - (7 + (3 + (growth size (p + 32) + 15))) -
    (3 + 3 * wordCount b.size + growth (memSize size (p + 32)) (p + 32 + b.size)) = remaining
  have gas : 200 + growth (memSize (memSize size (p + 32)) (p + 32 + b.size))
      (p + 32 + b.size + 32) ≤ remaining := by omega
  parse_until 15582
  cnorm [← Nat.add_assoc, show p + (b.size + 32) = p + 32 + b.size by omega,
    show p + b.size + 32 = p + 32 + b.size by omega, show b.size + p + 32 = p + 32 + b.size by omega]
  refine Triple.seq (mstore_wGA (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega)) ?_
  rw [keep_all_apart (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact .inl (by simp)
    · exact .inl (by have := below q old; omega))]
  simp only [Nat.reduceAdd]
  generalize he2 : remaining - 19 - (3 + growth (memSize (memSize size (p + 32))
    (p + 32 + b.size)) (p + 32 + b.size + 32)) = last
  have lastGas : 150 ≤ last := by omega
  parse_until 15633
  cnorm [and_not31, ← Nat.add_assoc]
  refine Triple.seq (Known.of_atGA fun _ => jumpGA
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) hj) ?_
  refine Triple.of_imp fun _ h => ?_
  have hz := h.read List.mem_cons_self (offset := 0) (length := padded b.size - b.size)
    (by rw [size_wordBytes]; unfold padded; omega)
  rw [wordBytes_zero, read_zeros (by unfold padded; omega), Nat.add_zero] at hz
  rw [show p + (b.size + 31 - (b.size + 31) % 32) + 32 = p + 32 + padded b.size by
    unfold padded; omega] at hz
  refine ⟨_, hz.mono ?_⟩
  intro q hq
  rcases List.mem_cons.mp hq with rfl | old
  · exact List.mem_cons_self
  · exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ old)


/-- Between the two calls of the bytes helper, _verifiesKey fills the two remaining
head words with the digest and the relative offset of the signature. -/
theorem verifierOffsets (hb : p < 2 ^ 64)
    (hk : k < 65536) (hs : p + 132 ≤ size) (ht : tail.length ≤ 65)
    (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ p + 68 ∨ p + 132 ≤ q.1) :
    Hoare fork (KnownAny CODE message 0x3d25
      (w (p + 164 + padded k) :: 0 :: w (p + 36) :: w n :: w so :: digest :: w k :: w ko ::
        0x32e9#256 :: tail) size facts state substate rd)
      (fun e => KnownAny CODE message 0x3ccb
        (w so :: w n :: w (p + 164 + padded k) :: 0x3d3e#256 :: w (p + 164 + padded k) ::
          0 :: w (p + 36) :: w n :: w so :: digest :: w k :: w ko :: 0x32e9#256 :: tail)
        size ((p + 100, wordBytes (w (128 + padded k))) :: (p + 68, wordBytes digest) :: facts)
        state substate rd e ∨ Failed e) := by
  refine any_of (cost := 120) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have := padded_lt k
  parse_until 15659
  cnorm [show p + 36 + 32 = p + 68 by omega]
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega), keep_all_apart (by intro q hq; have := hm q hq; omega)]
  simp only [Nat.reduceAdd]
  parse_until 15667
  cnorm [show p + 164 + padded k - (p + 36) = 128 + padded k by omega,
    show p + 36 + 64 = p + 100 by omega]
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega), keep_all_apart (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact .inl (by simp [size_wordBytes])
    · have := hm q old; omega)]
  simp only [Nat.reduceAdd]
  parse_until 15563
  rw [← Nat.add_assoc p 164, show p + 164 + padded k - (p + 36) = 128 + padded k by omega]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

def argumentFacts (p : Nat) (key signature : ByteArray) (digest : U256)
    (facts : List (Nat × ByteArray)) :=
  bytesFacts (p + 164 + padded key.size) signature
    ((p + 100, wordBytes (w (128 + padded key.size))) :: (p + 68, wordBytes digest) ::
      bytesFacts (p + 132) key ((p + 36, wordBytes 96#256) :: (64, wordBytes (w p)) :: facts))

def argumentSize (size p : Nat) (key signature : ByteArray) :=
  bytesSize (bytesSize (memSize size (p + 68)) (p + 132) key.size)
    (p + 164 + padded key.size) signature.size

/-- The two dynamic arguments are in place when _verifiesKey receives the end pointer. -/
theorem verifierPayload (hf : .shapella ≤ fork) {key signature : ByteArray}
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) (ht : tail.length ≤ 65)
    (hm : ∀ q ∈ facts, q.1 + q.2.size ≤ p)
    (hko : ko < 2 ^ 64) (hk : key.size < 65536) (kf : ko + key.size ≤ message.data.size)
    (ke : slice message.data ko (ko + key.size) = key)
    (hso : so < 2 ^ 64) (hn : signature.size < 65536)
    (sf : so + signature.size ≤ message.data.size)
    (se : slice message.data so (so + signature.size) = signature) :
    Hoare fork (KnownAny CODE message 0x32d5
      (w signature.size :: w so :: digest :: w key.size :: w ko :: tail)
      size ((64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x3d3e
        (w (p + 164 + padded key.size + 32 + padded signature.size) ::
          w (p + 164 + padded key.size) :: 0 :: w (p + 36) :: w signature.size :: w so ::
          digest :: w key.size :: w ko :: 0x32e9#256 :: tail)
        (argumentSize size p key signature) (argumentFacts p key signature digest facts)
        state substate rd e ∨ Failed e) := by
  have early : ∀ q ∈ (p + 36, wordBytes 96#256) :: (64, wordBytes (w p)) :: facts,
      q.1 + q.2.size ≤ p + 68 := by
    simp only [List.forall_mem_cons, size_wordBytes]
    exact ⟨by omega, by omega, fun q h => by have := hm q h; omega⟩
  have kp := padded_lt key.size
  have kl := le_padded key.size
  refine Hoare.any_seq (verifierHead hf hp hb ht hm) ?_
  refine Hoare.any_seq (verifierBytes hf (by omega) hko hk kf ke (by simp; omega)
    (fun q h => by have := early q h; omega) (by evm_dest [CODE, CODE_NAT, CODE_SIZE])) ?_
  refine Hoare.any_seq (verifierOffsets hb hk ?_ ht ?_) ?_
  · unfold bytesSize
    exact Nat.le_trans (by omega) (le_memSize' _ _)
  · simp only [bytesFacts, List.forall_mem_cons]
    exact ⟨.inr (by omega), .inr (by omega), .inr (by omega),
      .inl (by rw [size_wordBytes]; omega), .inl (by rw [size_wordBytes]; omega),
      fun q h => .inl (by have := hm q h; omega)⟩
  refine verifierBytes hf (by omega) hso hn sf se (by simp; omega) ?_
    (by evm_dest [CODE, CODE_NAT, CODE_SIZE])
  simp only [bytesFacts, List.forall_mem_cons, size_wordBytes, size_zeros]
  exact ⟨by omega, by omega, by omega, by omega, by omega, by omega, by omega, fun q h => by
    have := hm q h; omega⟩

end WeightedValidator
