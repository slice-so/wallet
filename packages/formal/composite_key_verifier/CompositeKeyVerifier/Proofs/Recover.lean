import CompositeKeyVerifier.Proofs.RecoverCall
import CompositeKeyVerifier.Proofs.RecoverExit

/-!
# The check of a 20-byte member

`address_safe`: from `_verifies` (`0x51b`) for a 20-byte member `A`, at any gas, with memory of any
size from 128 bytes and the free memory pointer `p` from `0x60` up, every run that ends with no
error returns the word of refusal, or reaches the head of the loop at the next member, with one
more member signed, the entry used, the same size of memory and the free memory pointer restored
to `p`, and `recovered dg entry % 2 ^ 160 = A`, `entry` being the entry's signature in the call
data. The states that the run leaves read as the one it starts from. The code uses only the
scratch space `0x00`-`0x80` and writes the word of refusal at `p`.

The run refuses whenever the call to ECRECOVER fails (too little gas, or too deep), even for a
signature that `recovered` takes to the member: soundness only.
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}
  {message : Message fork} {Q : Evm fork Nat → Prop}

/-- A run from every known frame with at least `cost` gas, to frames of `R` that do not depend on
the gas, from a known frame with any gas. -/
theorem safe_any {pc : Nat} {stack : List U256} {facts : List (Nat × ByteArray)}
    {size : Nat} {state : TransactionState} {substate : Substate} {rd : ByteArray} {cost : Nat}
    {R : Evm fork Nat → Prop} (hR : ∀ k evm, R (addGas k evm) → R evm)
    (h : ∀ g, cost ≤ g → HoareGA fork (Known CODE message pc stack size facts g state substate rd) R)
    (hr : ∀ evm, R evm → Safe bound runChild Q evm) {evm : Evm fork Nat}
    (hk : KnownAny CODE message pc stack size facts state substate rd evm) :
    Safe bound runChild Q evm := by
  obtain ⟨g, hk⟩ := hk
  obtain ⟨after, hreach, ⟨k, hq⟩ | hf⟩ := HoareGA.low (h (g + cost) (by omega)) evm
    ⟨cost, Known.addGas hk⟩
  · exact Safe.of_reaches (hreach.mono fun hs => .step hs) (hr _ (hR k _ hq))
  · exact Safe.of_reaches (hreach.mono fun hs => .step hs) (Safe.of_failed hf)

theorem knownAny_of_addGas {pc : Nat} {stack : List U256} {facts : List (Nat × ByteArray)}
    {size : Nat} {state : TransactionState} {substate : Substate} {rd : ByteArray} (k : Nat)
    (evm : Evm fork Nat)
    (h : KnownAny CODE message pc stack size facts state substate rd (addGas k evm)) :
    KnownAny CODE message pc stack size facts state substate rd evm :=
  let ⟨_, hk⟩ := h
  ⟨_, (Known.of_addGas hk).2⟩

/-- A run to a known frame is a run to a known frame with some gas. -/
theorem toAny {P : Evm fork Nat → Prop} {pc : Nat} {stack : List U256}
    {size : Nat} {facts : List (Nat × ByteArray)} {gas : Nat} {state : TransactionState}
    {substate : Substate} {rd : ByteArray}
    (h : HoareGA fork P (Known CODE message pc stack size facts gas state substate rd)) :
    HoareGA fork P (KnownAny CODE message pc stack size facts state substate rd) :=
  Triple.consequence h (fun _ h => h) fun _ h => ⟨_, h⟩

/-- From the call to ECRECOVER on `input` (`0x6ae`) to the end of the check. -/
theorem call_safe (hfork : .shapella ≤ fork) (meets : Meets RunsPrecompile runChild)
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    {N A i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hAb : A < 2 ^ 160) (hA0 : A ≠ 0)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {p size : Nat} (hp : 96 ≤ p) (hp' : p < 2 ^ 254)
    (hmem : 128 ≤ size)
    (hstop : ∀ st sub evm, ReadsAs st state → Returned st sub false evm → Q evm)
    (hnext : ∀ st sub rd' evm, ReadsAs st state → recoverOut input % 2 ^ 160 = A →
      KnownAny CODE message 688 (headStack (i + 1) (s + 1) (a + 3 + N) (m + 22) dg c t sigLen sd
        hash keyLen) size [(64, wordBytes (w p))] st sub rd' evm → Safe bound runChild Q evm)
    {G : U256} {g : Nat} {evm : Evm fork Nat}
    (h : Known CODE message 1711 (G :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 ::
      callRest N A i s a m dg c t sigLen sd hash keyLen p) size facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  refine staticcall_one_safe hfork meets hpre hcode1 hin hsize hmem ?_ ?_ h
  · intro h32 g' st sub e hreads hk
    have hk' : Known CODE message 1712 (1 :: callRest N A i s a m dg c t sigLen sd hash keyLen p) size
        [(64, wordBytes (w (beAt (Precompiles.Ecrecover.compute input) 0 32)))] g' st sub
        (Precompiles.Ecrecover.compute input) e := by
      rw [wordBytes_beAt h32]; exact hk
    have hout : recoverOut input = beAt (Precompiles.Ecrecover.compute input) 0 32 := by
      simp [recoverOut, h32]
    by_cases heq : beAt (Precompiles.Ecrecover.compute input) 0 32 % 2 ^ 160 = A
    · exact safe_any knownAny_of_addGas
        (fun _ hg => toAny (after_call_eq hfork hb h32 heq hmem hg)) (fun e' he => hnext st sub _ e' hreads
          (by rw [hout]; exact heq) he) ⟨_, hk'⟩
    · exact safe_any (fun _ _ h => h) (fun _ hg => after_call_ne hfork hb h32 hAb heq hmem hp hp' hg)
        (fun e' he => Safe.of_stopped he.1 fun _ => hstop st sub e' hreads he) ⟨_, hk'⟩
  · intro flag g' st sub e hreads hk
    exact safe_any (fun _ _ h => h) (fun _ hg => after_call_empty hfork hb hAb hA0 hmem hp hp' hg)
      (fun e' he => Safe.of_stopped he.1 fun _ => hstop st sub e' hreads he) ⟨_, hk⟩

theorem length_callStack {N A i s a m c t sigLen sd hash keyLen dg p : Nat} :
    (1#256 :: (0 : U256) :: 128#256 :: 64#256 :: 32#256 ::
      callRest N A i s a m dg c t sigLen sd hash keyLen p).length < STACK_LIMIT := by
  simp [callRest, headStack, STACK_LIMIT]

/-- The words written for a 64-byte signature are the input of ECRECOVER. -/
theorem join64 {data : ByteArray} {off dg : Nat} (hdg : dg < 2 ^ 256) {pc : Nat}
    {stack : List U256} {size gas : Nat} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} {evm : Evm fork Nat}
    (hk : Known CODE message pc stack size (facts64 data off dg) gas state substate rd evm) :
    Known CODE message pc stack size ((0, input64 data off dg) :: facts64 data off dg) gas state
      substate rd evm := by
  have b1 := beAt32_lt data off
  have b2 := beAt32_lt data (off + 32)
  have hk := ((hk.join (start := 0) (first := wordBytes (w dg))
    (second := wordBytes (w (beAt data (off + 32) 32 / 2 ^ 255 + 27)))
    (List.mem_cons_self ..) (by simp only [size_wordBytes]; simp [facts64])).join
    (second := wordBytes (w (beAt data off 32))) (List.mem_cons_self ..)
    (by simp only [ByteArray.size_append, size_wordBytes]; simp [facts64])).join
    (second := wordBytes (w (beAt data (off + 32) 32 % 2 ^ 255))) (List.mem_cons_self ..)
    (by simp only [ByteArray.size_append, size_wordBytes]; simp [facts64])
  rw [wordBytes_w hdg, wordBytes_w (by omega), wordBytes_w b1, wordBytes_w (by omega)] at hk
  exact hk.mono fun f hf => by
    rcases List.mem_cons.mp hf with rfl | hf
    · exact List.mem_cons_self ..
    · exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf))

/-- The words written for a 65-byte signature are the input of ECRECOVER. -/
theorem join65 {data : ByteArray} {off dg : Nat} (hdg : dg < 2 ^ 256) {pc : Nat}
    {stack : List U256} {size gas : Nat} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} {evm : Evm fork Nat}
    (hk : Known CODE message pc stack size (facts65 data off dg) gas state substate rd evm) :
    Known CODE message pc stack size ((0, input65 data off dg) :: facts65 data off dg) gas state
      substate rd evm := by
  have hk := (hk.join (start := 0) (first := wordBytes (w dg))
    (second := wordBytes (w (beAt data (off + 64) 32 / 2 ^ 248)))
    (List.mem_cons_self ..) (by simp only [size_wordBytes]; simp [facts65])).join
    (second := ⟨(bufferRead data off 64).toArray⟩) (List.mem_cons_self ..)
    (by simp only [ByteArray.size_append, size_wordBytes]; simp [facts65])
  rw [wordBytes_w hdg, wordBytes_w (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) (beAt32_lt _ _)),
    word_bufferRead_64, beAt_div248, ← ByteArray.append_assoc] at hk
  exact hk.mono fun f hf => by
    rcases List.mem_cons.mp hf with rfl | hf
    · exact List.mem_cons_self ..
    · exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf)

/-- The check of a 20-byte member `A` against the entry of `N` bytes at `a + 3 + sd` of the call
data, from any gas. -/
theorem address_safe (hfork : .shapella ≤ fork) (meets : Meets RunsPrecompile runChild)
    {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    {N A i s a m c t sigLen sd hash keyLen dg : Nat}
    (hb : HeadBounds i s a m c t sigLen sd keyLen dg) (hA : beAt message.data (m + 134) 20 = A)
    (hA0 : A ≠ 0) (hN : N < 2 ^ 16) (hfit : a + 3 + sd + N ≤ message.data.size)
    {p size : Nat} (hp : 96 ≤ p) (hp' : p < 2 ^ 254) (hmem : 128 ≤ size)
    (hstop : ∀ st sub evm, ReadsAs st state → Returned st sub false evm → Q evm)
    (hnext : ∀ st sub rd' evm, ReadsAs st state →
      recovered dg (slice message.data (a + 3 + sd) (a + 3 + sd + N)) % 2 ^ 160 = A →
      KnownAny CODE message 688 (headStack (i + 1) (s + 1) (a + 3 + N) (m + 22) dg c t sigLen sd
        hash keyLen) size [(64, wordBytes (w p))] st sub rd' evm → Safe bound runChild Q evm)
    {evm : Evm fork Nat}
    (h : KnownAny CODE message 1307 (verifiesStack N 20 i s a m dg c t sigLen sd hash keyLen) size
      [(64, wordBytes (w p))] state substate rd evm) :
    Safe bound runChild Q evm := by
  have hAb : A < 2 ^ 160 := hA ▸ beAt20_lt message.data (m + 134)
  have hdg := hb.digest
  by_cases h64 : N = 64
  · subst h64
    refine safe_any knownAny_of_addGas (fun _ hg => toAny (to_call64 hfork hb hA hmem hg)) ?_ h
    rintro e ⟨g, hk⟩
    refine gas_safe length_callStack (fun G g' e hk => ?_) hk
    have hk := join64 hdg hk
    refine call_safe hfork meets hpre hcode1 hb hAb hA0 (List.mem_cons_self ..) ?_ hp hp' hmem hstop
      (fun st sub rd' e hreads hr => hnext st sub rd' e hreads ?_) hk
    · simp [input64, size_word]
    · rw [recovered_64 hfit]; exact hr
  by_cases h65 : N = 65
  · subst h65
    refine safe_any knownAny_of_addGas (fun _ hg => toAny (to_call65 hfork hb hA hmem hg)) ?_ h
    rintro e ⟨g, hk⟩
    refine gas_safe length_callStack (fun G g' e hk => ?_) hk
    have hk := join65 hdg hk
    refine call_safe hfork meets hpre hcode1 hb hAb hA0 (List.mem_cons_self ..) ?_ hp hp' hmem hstop
      (fun st sub rd' e hreads hr => hnext st sub rd' e hreads ?_) hk
    · simp [input65, size_word]
    · rw [recovered_65 hfit]; exact hr
  exact safe_any (fun _ _ h => h) (fun _ hg => other_refuses hfork hb hA hA0 hN h64 h65 hp hp' hg)
    (fun e he => Safe.of_stopped he.1 fun _ => hstop state substate e (ReadsAs.refl state) he) h

end CompositeKeyVerifier.Recover
