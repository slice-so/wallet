import WeightedValidator.Proofs.VerifierEncode

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size p q : Nat} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {tail : List U256} {a b c d f g h i : U256}

def selectorWord : U256 := 0x024ad31800000000000000000000000000000000000000000000000000000000#256

/-- _verifiesKey stores the payload length, advances the free pointer and replaces
the first four bytes of the word before the argument head with the selector. -/
theorem verifierFinish (hp : 128 ≤ p) (hb : q < 2 ^ 65) (hq : p + 68 ≤ q)
    (hs : q ≤ size) (ht : tail.length ≤ 65)
    (hm : ∀ x ∈ facts, 128 ≤ x.1 ∧ (x.1 + x.2.size ≤ p ∨ p + 68 ≤ x.1)) :
    Hoare fork (KnownAny CODE message 0x3d3e
      (w q :: a :: b :: c :: d :: f :: g :: h :: i :: 0x32e9#256 :: tail)
      size ((p + 36, wordBytes 96#256) :: (64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x33f8 (w p :: tail) size
        ((p + 32, wordBytes selectorWord) ::
          (64, wordBytes (w q)) :: (p, wordBytes (w (q - p - 32))) ::
          (p + 64, memoryReadBytes (wordBytes 96#256) 28 4) :: facts) state substate rd e ∨
        Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  parse_until 13037
  refine Triple.seq (mload_wGA (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (List.mem_cons_of_mem _ List.mem_cons_self)
    (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 13076
  rw [sub_w (by omega) (by omega), add_neg32 (by omega) (by omega)]
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega)]
  ekeep
  rw [keep_all_apart (by intro x hx; have := hm x hx; omega)]
  parse_until 13079
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by change 96 ≤ size; omega) (by omega)) ?_
  simp only [BitVec.reduceToNat]
  ekeep
  rw [keep_all_apart (by intro x hx; have := hm x hx; omega)]
  parse_until 13085
  cnorm [Nat.add_comm 32 p]
  refine mload_sel (by omega) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by simp) (by omega) fun X hX => ?_
  simp only [Nat.reduceAdd]
  parse_until 13151
  rw [hX, show bitwiseOr 0x024ad31800000000000000000000000000000000000000000000000000000000#256 0 = selectorWord by decide]
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega) (by omega)) ?_
  rw [w_toNat (by omega)]
  ekeep
  rw [keep_all_apart (by intro x hx; have := hm x hx; omega)]
  parse_until 13304
  simp only [show p + 64 - (p + 36) = 28 by omega,
    show p + 68 - (p + 64) = 4 by omega]
  exact Triple.of_imp fun _ hk => ⟨_, hk⟩

def payloadEnd (p : Nat) (key signature : ByteArray) :=
  p + 164 + padded key.size + 32 + padded signature.size

def payloadPieces (p : Nat) (key signature : ByteArray) (digest : U256)
    (facts : List (Nat × ByteArray)) :=
  bytesFacts (p + 164 + padded key.size) signature
    ((p + 100, wordBytes (w (128 + padded key.size))) :: (p + 68, wordBytes digest) ::
      bytesFacts (p + 132) key facts)

variable {key signature : ByteArray} {digest : U256}

/-- The ranges kept by verifierFinish form the canonical ERC-7913 call, including
the four bytes of the key offset that lie beyond the selector store. -/
theorem verifierLayout {mem : ByteArray} (hk : key.size < 65536) (hn : signature.size < 65536)
    (held : HoldsAll mem ((p + 32, wordBytes selectorWord) ::
      (p + 64, memoryReadBytes (wordBytes 96#256) 28 4) ::
      payloadPieces p key signature digest facts)) :
    Holds mem (p + 32) (verifyCalldata key digest.toNat signature) := by
  simp only [HoldsAll, payloadPieces, bytesFacts, List.forall_mem_cons] at held
  obtain ⟨sel, last, sp, sb, sl, off, dg, kp, kb, kl, _⟩ := held
  have join : ∀ {s t : Nat} {x y : ByteArray}, Holds mem s x → Holds mem t y →
      s + x.size = t → Holds mem s (x ++ y) := by
    intro s t x y hx hy he
    exact hx.append (he ▸ hy)
  have firstWord := join sel last (by rw [size_wordBytes])
  rw [show wordBytes selectorWord ++ memoryReadBytes (wordBytes 96#256) 28 4 =
      beBytes 4 VERIFY_SELECTOR ++ word 96 by decide] at firstWord
  rw [wordBytes_toNat] at dg
  have := padded_lt key.size
  rw [wordBytes_w (by omega), show 128 + padded key.size = 96 + (encodeBytes key).size by
    rw [size_encodeBytes]; omega] at off
  have dynamic : ∀ {s : Nat} {b : ByteArray}, b.size < 65536 →
      Holds mem s (wordBytes (w b.size)) → Holds mem (s + 32) b →
      Holds mem (s + 32 + b.size) (zeros (padded b.size - b.size)) →
      Holds mem s (encodeBytes b) := by
    intro s b hb hl hv hz
    rw [wordBytes_w (by omega)] at hl
    rw [show padded b.size - b.size = (32 - b.size % 32) % 32 by unfold padded; omega] at hz
    exact join (join hl hv (by rw [size_word])) hz (by rw [ByteArray.size_append, size_word]; omega)
  unfold verifyCalldata
  refine join (join (join (join firstWord dg ?_) off ?_) (dynamic hk kl kb kp) ?_)
    (dynamic hn sl sb sp) ?_ <;>
    simp only [ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]; omega

/-- The complete encoding in _verifiesKey preserves the ranges below the free pointer. -/
theorem verifierEncode (hf : .shapella ≤ fork) {ko so : Nat}
    (hp : 128 ≤ p) (hb : p < 2 ^ 64) (ht : tail.length ≤ 65)
    (hm : ∀ x ∈ facts, 128 ≤ x.1 ∧ x.1 + x.2.size ≤ p)
    (hko : ko < 2 ^ 64) (hk : key.size < 65536) (kf : ko + key.size ≤ message.data.size)
    (ke : slice message.data ko (ko + key.size) = key)
    (hso : so < 2 ^ 64) (hn : signature.size < 65536)
    (sf : so + signature.size ≤ message.data.size)
    (se : slice message.data so (so + signature.size) = signature) :
    let data := verifyCalldata key digest.toNat signature
    Hoare fork (KnownAny CODE message 0x32d5
      (w signature.size :: w so :: digest :: w key.size :: w ko :: tail)
      size ((64, wordBytes (w p)) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x33f8 (w p :: tail)
        (argumentSize size p key signature)
        ((p, wordBytes (w data.size)) :: (p + 32, data) ::
          (64, wordBytes (w (payloadEnd p key signature))) :: facts) state substate rd e ∨
        Failed e) := by
  intro data
  refine Hoare.any_seq (verifierPayload hf hp hb ht (fun x hx => (hm x hx).2)
    hko hk kf ke hso hn sf se) ?_
  rintro e ⟨gas, ready⟩
  have kp := padded_lt key.size
  have sp := padded_lt signature.size
  let q := payloadEnd p key signature
  have fit : q ≤ argumentSize size p key signature := by
    unfold argumentSize bytesSize
    refine Nat.le_trans ?_ (le_memSize' _ _)
    unfold q payloadEnd
    omega
  have apart : ∀ x ∈ payloadPieces p key signature digest facts,
      128 ≤ x.1 ∧ (x.1 + x.2.size ≤ p ∨ p + 68 ≤ x.1) := by
    simp only [payloadPieces, bytesFacts, List.forall_mem_cons]
    refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, fun x hx => ⟨(hm x hx).1, .inl (hm x hx).2⟩⟩ <;>
      omega
  obtain ⟨last, steps, result | fail⟩ := verifierFinish hp (by unfold q payloadEnd; omega)
    (by unfold q payloadEnd; omega) fit ht apart e ⟨gas, ready.mono (by
      intro x hx
      simp only [argumentFacts, payloadPieces, bytesFacts, List.mem_cons] at hx ⊢
      rcases hx with h | h | h | h | h | h | h | h | h | h | h <;> simp only [h, true_or, or_true])⟩
  · obtain ⟨g', frame⟩ := result
    refine ⟨last, steps, .inl ⟨g', frame.1, frame.2.1, frame.2.2.1, ?_⟩⟩
    have held := frame.2.2.2
    simp only [HoldsAll, List.forall_mem_cons] at held ⊢
    obtain ⟨sel, ptr, len, last4, pieces⟩ := held
    have length : q - p - 32 = data.size := by
      unfold q payloadEnd data
      rw [size_verifyCalldata, sigOffset]
      omega
    rw [length] at len
    refine ⟨len, verifierLayout (facts := facts) hk hn ?_, ptr, ?_⟩
    · simp only [HoldsAll, List.forall_mem_cons]
      exact ⟨sel, last4, pieces⟩
    · intro x hx
      exact pieces x (by simp [payloadPieces, bytesFacts, hx])
  · exact ⟨last, steps, .inr fail⟩

end WeightedValidator
