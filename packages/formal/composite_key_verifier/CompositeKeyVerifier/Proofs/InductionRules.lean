import BytecodeLogic.Calldata
import CompositeKeyVerifier.Proofs.InductionHead

/-!
# What the induction over the loop of `_verify` takes

The loop's induction (`Proofs/Induction.lean`) holds over one shape of memory at the head of the
loop, indexed by the member (`Shape`), and takes the checks of members (`MemberCheck`), which it
does not prove.

- `Shape i`: the free memory pointer `p` and the size of memory, each at most `2 ^ 18` bytes per
  member past what the digest leaves; nothing else of memory is known.
- `exit_shape`, `member_refuses_shape`, `entry_refuses_shape`: from a head of shape `Shape i`, at
  any gas, the exit returns whether `threshold` members signed and the signature is read; a member
  that does not parse, or an entry that runs past the end of the signature, makes `verify` return
  the word of refusal; each run may stop with an error instead.
- `MemberCheck`: from `_verifies` (`0x51b`) with a nonzero or long member and an entry that fits,
  every run that ends with no error returns the word of refusal, or comes back to the head of the
  loop at the next member, with the entry used, a shape `Shape (i + 1)`, and
  `check member entrySignature = true`.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork}

/-- The frame stopped with no error, returning the word of `b`, with a state and a substate of
`Rel`. -/
def Stopped (Rel : State.TransactionState → Substate → Prop) (b : Bool) (evm : Evm fork Nat) :
    Prop :=
  evm.running = false ∧ evm.error = none ∧ evm.output = resultWord b ∧
    Rel evm.state evm.substate

/-- The end of a run of `verify`: a state and a substate of `Rel`, and the word of refusal, or the
word of acceptance when `b` holds. -/
def Ends (Rel : State.TransactionState → Substate → Prop) (b : Bool) (evm : Evm fork Nat) :
    Prop :=
  Rel evm.state evm.substate ∧
    (evm.output = resultWord false ∨ (evm.output = resultWord true ∧ b = true))

/-- The memory at the head of the loop at the member of index `i`: the free memory pointer `p` and
the size of memory are at most `2 ^ 18` bytes per member checked past what the digest leaves
(`0x1e2` and 512 bytes), and nothing is known of memory but the pointer. A member checked by a
verifier moves both up by the call data of its STATICCALL, less than `2 ^ 18` bytes; a member
checked by ECRECOVER, or passed over, keeps both. -/
def Shape (i size : Nat) (facts : List (Nat × ByteArray)) : Prop :=
  ∃ p, 482 ≤ p ∧ p ≤ 482 + i * 2 ^ 18 ∧ 512 ≤ size ∧ size ≤ 512 + i * 2 ^ 18 ∧
    facts = [(64, wordBytes (w p))]

/-- The shape that the digest leaves. -/
theorem shape_start : Shape 0 512 [(64, wordBytes 482#256)] :=
  ⟨482, Nat.le_refl _, Nat.le_add_right _ _, Nat.le_refl _, Nat.le_add_right _ _, rfl⟩

/-- A shape at one member is one at the next. -/
theorem Shape.succ {i size : Nat} {facts : List (Nat × ByteArray)} (h : Shape i size facts) :
    Shape (i + 1) size facts := by
  obtain ⟨p, h1, h2, h3, h4, h5⟩ := h
  refine ⟨p, h1, ?_, h3, ?_, h5⟩ <;> rw [Nat.add_one_mul] <;> generalize 2 ^ 18 = K at * <;> omega

/-- The free memory pointer of a shape at a member of index below 256. -/
theorem Shape.ptr {i size : Nat} {facts : List (Nat × ByteArray)} (h : Shape i size facts)
    (hi : i < 256) : ∃ p, 482 ≤ p ∧ p < 2 ^ 254 ∧ facts = [(64, wordBytes (w p))] := by
  obtain ⟨p, h1, h2, -, -, h5⟩ := h
  refine ⟨p, h1, ?_, h5⟩
  have := Nat.mul_le_mul_right (2 ^ 18) (Nat.le_of_lt_succ hi)
  have h255 : (255 : Nat) * 2 ^ 18 < 2 ^ 254 - 482 := by decide
  generalize 2 ^ 18 = K at *
  generalize 2 ^ 254 = B at *
  omega

/-- `exit_ptr` from a shape, at any gas. -/
theorem exit_shape {message : Message fork} {size : Nat} {facts : List (Nat × ByteArray)}
    {i s a m c t sigLen sd hash keyLen dg : Nat} {state : State.TransactionState}
    {substate : Substate} {rd : ByteArray}
    (hM : Shape i size facts) (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : c ≤ i) :
    Hoare fork (KnownAny CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen) size
        facts state substate rd)
      (fun evm => Returned state substate (decide (s = t ∧ a = sigLen)) evm ∨ Failed evm) := by
  obtain ⟨p, hp, hp', rfl⟩ := hM.ptr hb.index
  exact any_of (cost := 400 + growth _ (p + 32)) (fun _ _ h => Returned.of_addGas h)
    fun _ hg => exit_ptr hb hi hp hp' hg

/-- `member_refuses_ptr` from a shape, at any gas. -/
theorem member_refuses_shape (hfork : .shapella ≤ fork) {message : Message fork} {size : Nat}
    {facts : List (Nat × ByteArray)} {i s a m c t sigLen sd hash keyLen dg L A : Nat}
    {state : State.TransactionState} {substate : Substate} {rd : ByteArray}
    (hM : Shape i size facts) (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hi : i < c)
    (hL : beAt message.data (m + 132) 2 = L) (hLb : L < 2 ^ 16)
    (hA : beAt message.data (m + 134) 20 = A) (hAb : A < 2 ^ 160)
    (hbad : keyLen < m + 2 ∨ keyLen < m + 2 + L ∨ L < 20 ∨ (L = 20 ∧ A = 0)) :
    Hoare fork (KnownAny CODE message 688 (headStack i s a m dg c t sigLen sd hash keyLen) size
        facts state substate rd)
      (fun evm => Returned state substate false evm ∨ Failed evm) := by
  obtain ⟨p, hp, hp', rfl⟩ := hM.ptr hb.index
  exact any_of (cost := 1500 + growth _ (p + 32)) (fun _ _ h => Returned.of_addGas h)
    fun _ hg => member_refuses_ptr hfork hb hi hL hLb hA hAb hbad hp hp' hg

/-- `entry_refuses_ptr` from a shape, at any gas. -/
theorem entry_refuses_shape (hfork : .shapella ≤ fork) {message : Message fork} {size : Nat}
    {facts : List (Nat × ByteArray)} {i s a m c t sigLen sd hash keyLen dg next N : Nat}
    {state : State.TransactionState} {substate : Substate} {rd : ByteArray}
    (hM : Shape i size facts) (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hE : beAt message.data (a + sd) 32 / 2 ^ 248 = i) (hst : s < t) (has : a < sigLen)
    (hN : beAt message.data (a + (1 + sd)) 2 = N) (hNb : N < 2 ^ 16)
    (hbad : sigLen < a + 3 ∨ sigLen < a + 3 + N) :
    Hoare fork (KnownAny CODE message 972 (memberStack next i s a m dg c t sigLen sd hash keyLen)
        size facts state substate rd)
      (fun evm => Returned state substate false evm ∨ Failed evm) := by
  obtain ⟨p, hp, hp', rfl⟩ := hM.ptr hb.index
  exact any_of (cost := 1500 + growth _ (p + 32)) (fun _ _ h => Returned.of_addGas h)
    fun _ hg => entry_refuses_ptr hfork hb hE hst has hN hNb hbad hp hp' hg

/-- What a block that checks a member must provide, for members whose length `L` meets `Long`
(`(· = 20)`: an address, checked by ECRECOVER; `(20 < ·)`: a verifier and its key, checked by a
STATICCALL). From `_verifies` (`0x51b`, where `to_verifies` ends) with the shape `Shape i`, a state
and substate of `Rel`, the member of length `L` at byte `m` of the key, not the zero address when it
has 20 bytes (the loop refuses that one before), and an entry of index `i` at byte `a` of the
signature that fits, with `N` bytes of signature: every run that ends with no error ends in `Q`,
when `Q` holds of every return of the word of refusal with a state and substate of `Rel`, and every
run that ends with no error from the head of the loop at the next member, with the entry used, one
more member signed, the shape `Shape (i + 1)`, a state and substate of `Rel` and any return data,
ends in `Q` once `check` passes for the member and the entry's signature. The threshold `t`, the
count `c` and the digest `dg` are those of the call. -/
def MemberCheck (bound : Nat) (runChild : MessageRunner fork Nat bound)
    (check : ByteArray → ByteArray → Bool)
    (Rel : State.TransactionState → Substate → Prop) (message : Message fork)
    (key signature : ByteArray) (hash t c dg : Nat) (Long : Nat → Prop) : Prop :=
  ∀ (i s a m L N size : Nat) (facts : List (Nat × ByteArray)) (state : State.TransactionState)
    (substate : Substate) (rd : ByteArray) (Q : Evm fork Nat → Prop) (evm : Evm fork Nat),
    Shape i size facts → Rel state substate →
    HeadBounds i s a m c t signature.size (sdOf key) key.size dg →
    beAt key m 2 = L → Long L → m + 2 + L ≤ key.size →
    (L = 20 → beAt key (m + 2) 20 ≠ 0) →
    s < t → a < signature.size → (byteAtOrZero signature a).toNat = i →
    beAt signature (a + 1) 2 = N → a + 3 + N ≤ signature.size →
    KnownAny CODE message 1307
      (verifiesStack N L i s a m dg c t signature.size (sdOf key) hash key.size) size facts
      state substate rd evm →
    (∀ stopped, Stopped Rel false stopped → Q stopped) →
    (∀ (size' : Nat) (facts' : List (Nat × ByteArray)) (state' : State.TransactionState)
        (substate' : Substate) (rd' : ByteArray) (next : Evm fork Nat),
      Shape (i + 1) size' facts' → Rel state' substate' →
      check (slice key (m + 2) (m + 2 + L)) (slice signature (a + 3) (a + 3 + N)) = true →
      KnownAny CODE message 688
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t signature.size (sdOf key) hash
          key.size) size' facts' state' substate' rd' next →
      Safe bound runChild Q next) →
    Safe bound runChild Q evm

/-- A check of the members of some lengths checks those of fewer lengths. -/
theorem MemberCheck.mono {bound : Nat} {runChild : MessageRunner fork Nat bound}
    {check : ByteArray → ByteArray → Bool} {Rel : State.TransactionState → Substate → Prop}
    {message : Message fork} {key signature : ByteArray} {hash t c dg : Nat}
    {Long Long' : Nat → Prop}
    (h : MemberCheck bound runChild check Rel message key signature hash t c dg Long)
    (hl : ∀ L, Long' L → Long L) :
    MemberCheck bound runChild check Rel message key signature hash t c dg Long' :=
  fun i s a m L N size facts state substate rd Q evm hM hR hb hLm hLL hk =>
    h i s a m L N size facts state substate rd Q evm hM hR hb hLm (hl L hLL) hk

end CompositeKeyVerifier
