import CompositeKeyVerifier.Proofs.VerifierCall
import CompositeKeyVerifier.Proofs.VerifierResult
import CompositeKeyVerifier.Proofs.AnyEntry
import BytecodeLogic.Reads
import BytecodeLogic.Frames

/-!
# The call to an ERC-7913 verifier, at any gas

`long_call_safe`: from the GAS before the STATICCALL of `ERC7913.verifies` (`0x6f8`), with the call
data `D` in memory, every run that ends with no error returns the word of refusal, or reaches the
head of the loop at the next member, with one more member signed. It reaches the head only when the
verifier `v` is `Accepting` for `D`. The states that the run leaves read as the one the call of
`verify` starts from.

The run refuses whenever the call fails (too little gas, too deep, or an error of the verifier),
even for a verifier that accepts: soundness only.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}
  {message : Message fork}

/-! ## Words -/

/-- The selector of `verify`, left-aligned in a word. -/
abbrev SELECTOR_WORD : Nat :=
  1036829295478026037710316140930652791116508914853706801996140073055342821376

theorem resultWord_true_eq_selector : resultWord true = wordBytes (w SELECTOR_WORD) := by
  rw [wordBytes_w (by decide)]
  simp [resultWord, VERIFY_SELECTOR]

/-- 32 bytes are the bytes of their word. -/
theorem wordBytes_beAt_word {out : ByteArray} (h : out.size = 32) :
    wordBytes (w (beAt out 0 32)) = out := by
  rw [← loadWord_eq, wordBytes_loadWord (by omega), memoryReadBytes_of_size h]

/-! ## GAS -/

/-- GAS at `0x6f8`, from any gas: it pushes some word, or the frame stops with an error. -/
theorem gas_safe_6f8 {stack : List U256} {size : Nat} {facts : List (Nat × ByteArray)}
    {g : Nat} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    {Q : Evm fork Nat → Prop} (hstack : stack.length < STACK_LIMIT)
    (hnext : ∀ (G : U256) g' evm, Known CODE message 1785 (G :: stack) size facts g' state
      substate rd evm → Safe bound runChild Q evm)
    {evm : Evm fork Nat} (h : Known CODE message 1784 stack size facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  have hlt : 1784 < CODE.size := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  have hbyte : CODE[1784] = 0x5a := by evm_code [CODE, CODE_NAT, CODE_SIZE]
  by_cases hg : 2 ≤ g
  · exact Safe.of_hoare (Known.of_at fun _ => gas_rule hlt hbyte hg hstack)
      (fun e he => hnext _ _ e he) h
  · refine Safe.of_hoare (gas_short (op := .gas) hlt hbyte (ofByte_of_decode rfl
      (Fork.frontier_le _)) (by evm_halts_frame)
      (by simp only [Op.constantGas, OPCODE_GAS, BASE]; omega)) (fun e he => ?_) h.1
    obtain ⟨hr, x, -, hf⟩ := he
    exact Safe.of_failed ⟨hr, by rw [hf.2.1]; simp⟩

/-! ## The answer -/

/-- From the frame after the STATICCALL (`AfterCall`), at any gas: every run that ends with no
error returns the word of refusal, or reaches the head of the loop at the next member, with the
verifier `Accepting` the call data. -/
theorem after_call_safe (hfork : .shapella ≤ fork) {Q : Evm fork Nat → Prop}
    {start : TransactionState} {p q v N L i s a m c t sigLen sd hash keyLen dg size : Nat}
    {D : ByteArray} {facts : List (Nat × ByteArray)}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hq : 96 ≤ q) (hq' : q < 2 ^ 64)
    (hfq : (64, wordBytes (w q)) ∈ facts)
    (hstop : ∀ st sub stopped, ReadsAs st start → Returned st sub false stopped → Q stopped)
    (hnext : ∀ st sub rd' next, ReadsAs st start → Accepting message start v D →
      KnownAny CODE message 688 (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t sigLen
        sd hash keyLen) size [(64, wordBytes (w q))] st sub rd' next →
      Safe bound runChild Q next)
    {evm : Evm fork Nat}
    (h : AfterCall message start v D (callStack p v N L i s a m dg c t sigLen sd hash keyLen) size
      facts evm) :
    Safe bound runChild Q evm := by
  obtain ⟨g, state, substate, rd, X, ok, hk, hX, hreads, hans⟩ := h
  have hM : beAt X 0 32 < 2 ^ 256 := beAt32_lt X 0
  have hXw := wordBytes_beAt_word hX
  have hr : rd.size % 2 ^ 256 < 2 ^ 256 := Nat.mod_lt _ (by decide)
  have hf : (if ok then 1 else 0) < 2 := by split <;> decide
  have hflag : (if ok then (1 : U256) else 0) = w (if ok then 1 else 0) := by
    cases ok <;> rfl
  rw [hflag, ← hXw] at hk
  by_cases hgood : rd.size % 2 ^ 256 = 32 ∧ beAt X 0 32 = SELECTOR_WORD ∧
      (if ok then 1 else 0) = 1
  · obtain ⟨hr32, hsel, hok⟩ := hgood
    have hok' : ok = true := by cases ok <;> simp_all
    obtain ⟨hanswer, hfirst⟩ := hans hok'
    have h32 : 32 ≤ rd.size := by
      have := Nat.mod_le rd.size (2 ^ 256)
      omega
    have hacc : Accepting message start v D := by
      refine accepting_of_answered hanswer hr32 ?_
      rw [← hfirst h32, ← hXw, hsel, resultWord_true_eq_selector]
    refine Safe.of_any (any_of (cost := 600) (fun _ _ h => let ⟨_, hk⟩ := h; ⟨_, (Known.of_addGas hk).2⟩)
      (fun _ hg => result_accepts hfork hb hM hf hr (ofNat_eq_w_mod rd.size)
        ⟨hr32, hsel, hok⟩ hg)) (fun e he => hnext state substate rd e hreads hacc ?_) ⟨g, hk⟩
    exact KnownAny.weaken_facts he fun f hf => by
      simp only [List.mem_singleton] at hf
      exact hf ▸ List.mem_cons_of_mem _ hfq
  · have hk' := Known.weaken_facts hk (facts' := (0, wordBytes (w (beAt X 0 32))) :: (64, wordBytes (w q)) ::
      facts) fun f hf => by
        rcases List.mem_cons.mp hf with rfl | hf
        · exact List.mem_cons_self
        rcases List.mem_cons.mp hf with rfl | hf
        · exact List.mem_cons_of_mem _ hfq
        · exact List.mem_cons_of_mem _ hf
    exact Safe.of_any (any_of (cost := 600 + growth size (q + 32)) (R := Returned state substate false)
      (fun _ _ h => Returned.of_addGas h)
      (fun _ hg => result_refuses hfork hb hq hq' hM hf hr (ofNat_eq_w_mod rd.size) hgood hg))
      (fun e he => Safe.of_stopped he.1 fun _ => hstop state substate e hreads he) ⟨g, hk'⟩

/-! ## The block -/

theorem length_verifierCallStack {p v N L i s a m c t sigLen sd hash keyLen dg len : Nat} :
    (w v :: w (p + 32) :: w len :: 0 :: 32#256 ::
      callStack p v N L i s a m dg c t sigLen sd hash keyLen).length < STACK_LIMIT := by
  simp [callStack, headStack, STACK_LIMIT]

/-- From the GAS before the STATICCALL to the verifier `v` (`0x6f8`), at any gas, with the call
data `D` in memory at `p + 32`, the free memory pointer `q` at `0x40` and every fact from 32 on:
every run that ends with no error returns the word of refusal, or reaches the head of the loop at
the next member, with the memory of the same size, and then `v` is `Accepting` for `D`. The
states it ends in read as `start`. -/
theorem long_call_safe (hfork : .shapella ≤ fork) (meets : Meets Runs runChild)
    {Q : Evm fork Nat → Prop} {start : TransactionState}
    {p q v len N L i s a m c t sigLen sd hash keyLen dg size : Nat} {D : ByteArray}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg)
    (hfact : (p + 32, D) ∈ facts) (hD : D.size = len) (hfq : (64, wordBytes (w q)) ∈ facts)
    (hfar : ∀ f ∈ facts, 32 ≤ f.1) (hp : p + 32 + len ≤ size) (hsize : size < 2 ^ 32)
    (hq : 96 ≤ q) (hq' : q < 2 ^ 32)
    (hreads : ReadsAs state start)
    (hstop : ∀ st sub stopped, ReadsAs st start → Returned st sub false stopped → Q stopped)
    (hnext : ∀ st sub rd' next, ReadsAs st start → Accepting message start v D →
      KnownAny CODE message 688 (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t sigLen
        sd hash keyLen) size [(64, wordBytes (w q))] st sub rd' next →
      Safe bound runChild Q next)
    {evm : Evm fork Nat}
    (h : KnownAny CODE message 1784 (w v :: w (p + 32) :: w len :: 0 :: 32#256 ::
      callStack p v N L i s a m dg c t sigLen sd hash keyLen) size facts state substate rd evm) :
    Safe bound runChild Q evm := by
  obtain ⟨g, hk⟩ := h
  refine gas_safe_6f8 length_verifierCallStack (fun G g' e hk' => ?_) hk
  exact staticcall_safe hfork meets (by omega) hp (by omega) hfact hD hfar hreads
    (fun e' he' => after_call_safe hfork hb hq (by omega) hfq hstop hnext he') hk'

end CompositeKeyVerifier
