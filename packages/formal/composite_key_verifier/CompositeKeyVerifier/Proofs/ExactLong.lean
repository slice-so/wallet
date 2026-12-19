import CompositeKeyVerifier.Proofs.ExactLongCall
import CompositeKeyVerifier.Proofs.ExactLongResult
import CompositeKeyVerifier.Proofs.LongCheck
import BytecodeLogic.ByteStrings

/-!
# The check of a member longer than 20 bytes, with enough gas

`long_on`: from `_verifies` (`0x51b`) for a member longer than 20 bytes whose verifier `v` settles
with `need` gas on the call data that the code encodes (`VerifierSettles`), with `longGas` gas and
room for one more frame, the check decides exactly (`LongEnd`): when `v` is `Accepting` that call
data, the run reaches the head of the loop at the next member, with one more member signed, memory
of `encodeSize` bytes, the free memory pointer `encodeEnd` and at most `longCost` gas spent;
otherwise `verify` returns the word of refusal. The runner may fail only on the message to the
verifier (`ToVerifier`), on which `processRunner` never fails. `long_on_spec` takes the hypothesis
on `verifyCalldata` of the rest of the member, the digest and the entry, which is that call data
(`encodedCall_spec`), and states the outcome with `signs` and `verifierAnswers`.

The run is the encoding of the call data (`Encode.encode`), GAS, the STATICCALL
(`staticcall_verifier_on`) and the reading of the answer (`result_accepts_cost`,
`result_refuses`). When the verifier's frame ends with an error, the code keeps one 64th of what
was left after the access to the verifier, and `longGas` makes that cover the refusal.
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open CompositeKeyVerifier.Encode
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- How the check of a member longer than 20 bytes ends, from a frame with `gas`, where `A` says
that the member signs: at the frame of the head of the loop `next`, with at most `cost` gas less,
memory of `size` bytes and the free memory pointer `q`, when `A`; with the word of refusal returned
otherwise. The states read as `start`. -/
def LongEnd (start : TransactionState) (A : Prop) (gas cost : Nat) (next : List U256)
    (size q : Nat) (evm : Evm fork Nat) : Prop :=
  (A ∧ ∃ g st sub rd', g ≤ gas ∧ gas ≤ g + cost ∧ ReadsAs st start ∧
      Known CODE message 688 next size [(64, wordBytes (w q))] g st sub rd' evm) ∨
    (¬A ∧ ∃ st sub, ReadsAs st start ∧ Returned st sub false evm)

/-- The gas that the check needs after the encoding: GAS (2), the access to the verifier and to its
delegate (at most 6000), and of the rest `r`, all but one 64th of which goes to the message, so
much that the message gets `need` (`need + need / 63 + 1` suffices) and that one 64th of `r`
covers the refusal: 600 gas of steps and the growth of memory by the word of refusal at `q`. -/
def callGas (B q need : Nat) : Nat :=
  6002 + need + need / 63 + 1 + 64 * (600 + growth B (q + 32))

/-- The gas with which the check decides: the encoding, then `callGas`. -/
def longGas (size p L N need : Nat) : Nat :=
  encodeCost size p L N + callGas (encodeSize size p L N) (encodeEnd p L N) need

/-- The most gas that the check spends when the member signs: the encoding, GAS (2), the access
(at most 6000), what the verifier uses (at most `need`) and 600 after the call. -/
def longCost (size p L N need : Nat) : Nat := encodeCost size p L N + 6602 + need

theorem length_callTail {p v N L i s a m c t sigLen sd hash keyLen dg : Nat} :
    (callTail p v N L i s a m dg c t sigLen sd hash keyLen).length + 7 < STACK_LIMIT := by
  simp [callTail, headStack, STACK_LIMIT]

/-- From the GAS before the STATICCALL (`0x6f8`) with `g1` gas, at least `callGas`, to the end of
the check, where the check started with `gas`, at least `g1`, and spent at most `E` to get here. -/
theorem after_encode (hfork : .shapella ≤ fork) {start : TransactionState} {need : Nat}
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {v N L i s a m c t sigLen sd hash keyLen dg p q len B g1 gas E : Nat} {D : ByteArray}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hsettle : VerifierSettles message start v D need) (hreads : ReadsAs state start)
    (hB : B < 2 ^ 64) (hp : p + 32 + len ≤ B) (h32 : 32 ≤ p) (hD : D.size = len)
    (hq : 96 ≤ q) (hq' : q < 2 ^ 64)
    (hg1 : callGas B q need ≤ g1) (hle : g1 ≤ gas) (hge : gas ≤ g1 + E) (hgw : gas < 2 ^ 256) :
    HoareOn fork Runs (ToVerifier message start need)
      (Known CODE message 1784 (w v :: w (p + 32) :: w len :: 0 :: 32#256 ::
          callTail p v N L i s a m dg c t sigLen sd hash keyLen) B
        [(p + 32, D), (64, wordBytes (w q))] g1 state substate rd)
      (LongEnd (message := message) start (Accepting message start v D) gas (E + 6602 + need)
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t sigLen sd hash keyLen) B q) := by
  unfold callGas at hg1
  have hlt : 1784 < CODE.size := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  have hbyte : CODE[1784] = 0x5a := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  have hlen := length_callTail (p := p) (v := v) (N := N) (L := L) (i := i) (s := s) (a := a)
    (m := m) (c := c) (t := t) (sigLen := sigLen) (sd := sd) (hash := hash) (keyLen := keyLen)
    (dg := dg)
  refine HoareOn.seq (HoareOn.of_hoare (Known.of_at fun _ => gas_rule hlt hbyte (by omega)
    (by simp only [List.length_cons]; omega))) ?_
  refine HoareOn.seq (staticcall_verifier_on hfork hsettle hdepth (p := p) (len := len) hB hp
    (by omega) List.mem_cons_self hD (fun f hf => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
      rcases hf with rfl | rfl
      · show 32 ≤ p + 32; omega
      · show 32 ≤ 64; omega) hreads (by omega) (by omega) (by omega) hlen) (HoareOn.of_hoare ?_)
  rintro evm ⟨st, sub, child, g, X, hk, hX, hXo, hst, hgG, hg64, hgerr, hiff⟩
  have hXw := wordBytes_beAt_word hX
  have hM : beAt X 0 32 < 2 ^ 256 := beAt32_lt X 0
  have hr : child.output.size % 2 ^ 256 < 2 ^ 256 := Nat.mod_lt _ (by decide)
  have hrd : BitVec.ofNat 256 child.output.size = w (child.output.size % 2 ^ 256) :=
    ofNat_eq_w_mod _
  by_cases hacc : Accepting message start v D
  · obtain ⟨he, hsz, hext⟩ := hiff.mpr hacc
    have h32o : 32 ≤ child.output.size := by
      have := Nat.mod_le child.output.size (2 ^ 256); omega
    have hXs : X = wordBytes (w SELECTOR_WORD) := by
      rw [hXo h32o, hext, resultWord_true_eq_selector]
    have hk' : Known CODE message 1786 (w 1 :: callStack p v N L i s a m dg c t sigLen sd hash
        keyLen) B ((0, wordBytes (w SELECTOR_WORD)) :: [(p + 32, D), (64, wordBytes (w q))]) g
        st sub child.output evm := by
      rw [← hXs]
      simp only [he, Option.isNone_none, ite_true] at hk
      exact hk
    have hg600 := hgerr he
    obtain ⟨after, hr2, g2, hg2le, hg2, hk2⟩ := (result_accepts_cost hfork hb (by decide)
      (by decide) (by decide) (by rw [hrd, hsz]) ⟨rfl, rfl, rfl⟩ (by omega)).toG.toHoare evm hk'
    refine ⟨after, hr2, .inl ⟨hacc, g2, st, sub, child.output, by omega, by omega, hst,
      Known.weaken_facts hk2 fun f hf => ?_⟩⟩
    simp only [List.mem_singleton] at hf
    subst hf
    simp
  · have hflag : (if child.error.isNone then (1 : U256) else 0) =
        w (if child.error.isNone then 1 else 0) := by
      cases child.error.isNone <;> rfl
    have hf : (if child.error.isNone then 1 else 0) < 2 := by split <;> decide
    have hk' : Known CODE message 1786 (w (if child.error.isNone then 1 else 0) :: callStack p v
        N L i s a m dg c t sigLen sd hash keyLen) B
        ((0, wordBytes (w (beAt X 0 32))) :: (64, wordBytes (w q)) :: []) g st sub child.output
        evm := by
      rw [← hflag, hXw]
      refine Known.weaken_facts hk fun f hf => ?_
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hf ⊢
      rcases hf with rfl | rfl <;> simp
    have hbad : ¬(child.output.size % 2 ^ 256 = 32 ∧ beAt X 0 32 = SELECTOR_WORD ∧
        (if child.error.isNone then 1 else 0) = 1) := by
      rintro ⟨hsz, hsel, hok⟩
      apply hacc
      have he : child.error = none := by
        cases h : child.error.isNone
        · simp [h] at hok
        · exact Option.isNone_iff_eq_none.mp h
      have h32o : 32 ≤ child.output.size := by
        have := Nat.mod_le child.output.size (2 ^ 256); omega
      refine hiff.mp ⟨he, hsz, ?_⟩
      rw [← hXo h32o, ← hXw, hsel, resultWord_true_eq_selector]
    obtain ⟨after, hr2, hret⟩ := (result_refuses hfork hb hq hq' hM hf hr hrd hbad
      (by omega)).toG.toHoare evm hk'
    exact ⟨after, hr2, .inr ⟨hacc, st, sub, hst, hret⟩⟩

/-- The check of a member longer than 20 bytes, whose verifier `v` settles with `need` gas on the
call data that the code encodes, with
`longGas` gas and room for one more frame: the member signs, and the loop goes on to the next
member, exactly when `v` is `Accepting` the call data that the code encodes; otherwise `verify`
refuses. -/
theorem long_on (hfork : .shapella ≤ fork) {start : TransactionState} {need : Nat}
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N L i s a m c t sigLen sd hash keyLen dg p size gas : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32) (hsize : size < 2 ^ 32)
    (hreads : ReadsAs state start)
    (hsettle : VerifierSettles message start (beAt message.data (m + 134) 20)
      (encodedCall message.data m (L - 20) dg (a + 3 + sd) N) need)
    (hg : longGas size p L N need ≤ gas) (hgw : gas < 2 ^ 256) :
    HoareOn fork Runs (ToVerifier message start need)
      (Known CODE message 1307 (verifiesStack N L i s a m dg c t sigLen sd hash keyLen) size
        [(64, wordBytes (w p))] gas state substate rd)
      (LongEnd (message := message) start
        (Accepting message start (beAt message.data (m + 134) 20)
          (encodedCall message.data m (L - 20) dg (a + 3 + sd) N))
        gas (longCost size p L N need)
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t sigLen sd hash keyLen)
        (encodeSize size p L N) (encodeEnd p L N)) := by
  obtain ⟨hq0, hq1, hlen, hsz0, hsz1⟩ := encode_bounds size p L N hLb hNb
  unfold longGas at hg
  unfold longCost
  refine HoareOn.seq (Q := fun e => ∃ g1, g1 ≤ gas ∧ gas ≤ g1 + encodeCost size p L N ∧
    Known CODE message 1784 (w (beAt message.data (m + 134) 20) :: w (p + 32) ::
      w (encodeLen L N) :: 0 :: 32#256 ::
      callTail p (beAt message.data (m + 134) 20) N L i s a m dg c t sigLen sd hash keyLen)
      (encodeSize size p L N)
      [(p + 32, encodedCall message.data m (L - 20) dg (a + 3 + sd) N),
        (64, wordBytes (w (encodeEnd p L N)))] g1 state substate rd e)
    (HoareOn.of_hoare ?_) ?_
  · intro evm hk
    obtain ⟨after, hr, g1, hg1, hk1⟩ :=
      (encode hfork hb h20 hLb hNb hp hp2 (by omega)).toG.toHoare evm hk
    have hle : after.gas ≤ evm.gas := hr.gasHeld_le Step.gasHeld_le
    have e1 : evm.gas = gas := hk.1.2.2.2.2.2.2.1
    have e2 : after.gas = g1 := hk1.1.2.2.2.2.2.2.1
    exact ⟨after, hr, g1, by omega, hg1, hk1⟩
  · intro bound runChild meets e ⟨g1, hle, hge, hk⟩ within
    have hmax : max size (p + 2 ^ 18) = size ∨ max size (p + 2 ^ 18) = p + 2 ^ 18 := by omega
    exact after_encode hfork hdepth hb hsettle hreads (by omega) hlen (by omega)
      (size_encodedCall _ _ _ _ _ _) (by omega) (by omega)
      (by omega) hle hge hgw bound runChild meets e hk within

/-- A member longer than 20 bytes signs exactly when its verifier is `Accepting` the call data
that the code builds for it. -/
theorem signs_iff_accepting {start : TransactionState} {key signature : ByteArray}
    {hash m L a N dg : Nat} (hdata : message.data = verifyCalldata key hash signature)
    (h20 : 20 < L) (hk : m + 2 + L ≤ key.size) (hs : a + 3 + N ≤ signature.size) :
    signs (verifierAnswers message start) (slice key (m + 2) (m + 2 + L)) dg
        (slice signature (a + 3) (a + 3 + N)) = true ↔
      Accepting message start (beAt message.data (m + 134) 20)
        (encodedCall message.data m (L - 20) dg (a + 3 + sdOf key) N) := by
  refine ⟨fun h => ?_, signs_of_accepting hdata h20 hk hs⟩
  have hsz : (slice key (m + 2) (m + 2 + L)).size = L := by
    rw [Recover.size_slice hk]; omega
  have hv : beAt (slice key (m + 2) (m + 2 + L)) 0 20 = beAt message.data (m + 134) 20 := by
    rw [BytecodeLogic.beAt_slice (by omega), hdata, show m + 134 = 132 + (m + 2 + 0) by omega]
    exact (beAt_key key hash signature (by omega)).symm
  have hsd : sdOf key = 4 + sigOffset key + 32 := by unfold sdOf sigOffset; omega
  rw [encodedCall_spec hdata hsd (by omega) hk hs]
  unfold signs at h
  rw [hsz, hv] at h
  simp only [show L ≠ 20 by omega, ite_false, verifierAnswers] at h
  exact @of_decide_eq_true _ (Classical.propDecidable _) h

/-- `long_on` on the call data of `verify(key, hash, signature)`, for the member at byte `m + 2` of
the key and the entry at byte `a` of the signature, whose verifier settles on the call data of
`verify` with the rest of the member, `dg` and the entry: the loop goes on exactly when the member
signs, with the answers of `verifierAnswers`. -/
theorem long_on_spec (hfork : .shapella ≤ fork) {start : TransactionState} {need : Nat}
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {key signature : ByteArray} {hash : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N L i s a m c t sigLen keyLen dg p size gas : Nat}
    (hb : HeadBounds i s a m c t sigLen (sdOf key) keyLen dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16)
    (hk : m + 2 + L ≤ key.size) (hs : a + 3 + N ≤ signature.size)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32) (hsize : size < 2 ^ 32)
    (hreads : ReadsAs state start)
    (hsettle : VerifierSettles message start (beAt message.data (m + 134) 20)
      (verifyCalldata (slice (slice key (m + 2) (m + 2 + L)) 20 L) dg
        (slice signature (a + 3) (a + 3 + N))) need)
    (hg : longGas size p L N need ≤ gas) (hgw : gas < 2 ^ 256) :
    HoareOn fork Runs (ToVerifier message start need)
      (Known CODE message 1307 (verifiesStack N L i s a m dg c t sigLen (sdOf key) hash keyLen)
        size [(64, wordBytes (w p))] gas state substate rd)
      (LongEnd (message := message) start
        (signs (verifierAnswers message start) (slice key (m + 2) (m + 2 + L)) dg
          (slice signature (a + 3) (a + 3 + N)) = true)
        gas (longCost size p L N need)
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t sigLen (sdOf key) hash keyLen)
        (encodeSize size p L N) (encodeEnd p L N)) := by
  have hsd : sdOf key = 4 + sigOffset key + 32 := by unfold sdOf sigOffset; omega
  rw [← encodedCall_spec hdata hsd (by omega) hk hs] at hsettle
  rw [signs_iff_accepting hdata h20 hk hs]
  exact long_on hfork hdepth hb h20 hLb hNb hp hp2 hsize hreads hsettle hg hgw

/-! ## Bounds for a loop -/

/-- The encoding costs at most 13988 gas besides the growth of memory: 1700 of steps and 3 per
word of the two parts it copies, each below `2 ^ 16` bytes. -/
theorem encodeCost_le {size p L N : Nat} (hLb : L < 2 ^ 16) (hNb : N < 2 ^ 16) :
    encodeCost size p L N ≤
      13988 + (memoryGasCost (encodeSize size p L N) - memoryGasCost size) := by
  have h1 := BytecodeLogic.wordCount_le (n := L - 20) (by omega)
  have h2 := BytecodeLogic.wordCount_le hNb
  unfold encodeCost
  omega

/-- The word of refusal at the end of the encoding grows memory by at most one word. -/
theorem growth_refusal_le {size p L N : Nat} (hmod : size % 32 = 0) :
    growth (encodeSize size p L N) (encodeEnd p L N + 32) ≤
      memoryGasCost (encodeSize size p L N + 32) - memoryGasCost (encodeSize size p L N) := by
  have hBmod : encodeSize size p L N % 32 = 0 := memSize_mod hmod
  have hE := le_memSize' size (p + 228 + padded (L - 20) + N)
  have hN : padded N < N + 32 := by unfold padded; omega
  have hle : memSize (encodeSize size p L N) (encodeEnd p L N + 32) ≤
      encodeSize size p L N + 32 := by
    unfold memSize
    split
    · omega
    · exact ceil32_le (by omega) (by unfold encodeEnd encodeSize at *; omega)
  have := memoryGasCost_mono hle
  unfold growth
  omega

end CompositeKeyVerifier.Exact
