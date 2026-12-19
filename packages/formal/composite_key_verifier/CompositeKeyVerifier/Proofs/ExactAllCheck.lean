import CompositeKeyVerifier.Proofs.ExactLong
import CompositeKeyVerifier.Proofs.ExactLongRunner
import CompositeKeyVerifier.Proofs.ExactLoop

/-!
# The check of either kind of member, with its memory bounded

From `_verifies` (`0x51b`), the check of a 20-byte member (`check_address`, by `address_on`) and of
a longer member whose verifier settles on the call data it is sent (`check_long`, by
`long_on_spec`), under the runner's assumption `RunsBoth` and the messages of `ToMember`. Both end
as `CheckEnd` says: when the member signs, at the head of the loop at the next member, with the free
memory pointer moved by at most `238 + L + N` bytes, memory at most 64 bytes past it, and at most
`20590 + need` gas spent besides the growth of memory; otherwise with the word of refusal returned.
The gas they ask is bounded by `top`, a bound on the size of memory that the run reaches.
-/

namespace CompositeKeyVerifier.Exact

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open CompositeKeyVerifier.Encode
open CompositeKeyVerifier.Recover (ADDRESS_COST)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

/-- How the check of a member ends, from a frame with `gas`, memory of `size` bytes and the free
memory pointer `p`, where `B` is whether the member signs: when `B`, at the frame of the head of
the loop `next`, with memory of `size'` bytes and the free memory pointer `q`, at most `238 + L + N`
bytes past `p`, memory at most 64 bytes past `q`, and at most `20590 + need` gas
spent besides the growth of memory; otherwise with the word of refusal returned. The states read
as `start`. -/
def CheckEnd (start : TransactionState) (B : Bool) (gas need p size L N : Nat) (next : List U256)
    (evm : Evm fork Nat) : Prop :=
  (B = true ∧ ∃ g q size' st sub rd', ReadsAs st start ∧ g ≤ gas ∧
      gas + memoryGasCost size ≤ g + 20590 + need + memoryGasCost size' ∧
      p ≤ q ∧ q ≤ p + 238 + L + N ∧ size ≤ size' ∧ size' ≤ q + 64 ∧
      Known CODE message 688 next size' [(64, wordBytes (w q))] g st sub rd' evm) ∨
    (B = false ∧ Done start false evm)

/-- The encoding moves the free memory pointer by at most `238 + L + N` bytes, and leaves memory
at most 64 bytes past it. -/
theorem encode_top {size p L N : Nat} (h20 : 20 ≤ L) (hsp : size ≤ p + 64) :
    encodeEnd p L N ≤ p + 238 + L + N ∧ encodeSize size p L N ≤ encodeEnd p L N + 64 := by
  have hK : padded (L - 20) < L - 20 + 32 := by unfold padded; omega
  have hN : padded N < N + 32 := by unfold padded; omega
  have hNle : N ≤ padded N := by unfold padded; omega
  have hE := memSize_le (size := size) (e := p + 228 + padded (L - 20) + N)
    (b := p + 196 + padded (L - 20) + padded N + 64) (by omega) (by omega)
  unfold encodeEnd encodeSize
  exact ⟨by omega, hE⟩

/-- The check of a 20-byte member `beAt key (m + 2) 20`, other than zero, against the entry of `N`
bytes at byte `a + 3` of the signature. -/
theorem check_address (hfork : .shapella ≤ fork) {start state : TransactionState}
    {substate : Substate} {rd : ByteArray} {key signature : ByteArray} {hash need top : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (start.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N i s a m c t dg p size gas : Nat}
    (hb : HeadBounds i s a m c t signature.size (sdOf key) key.size dg)
    (hk : m + 2 + 20 ≤ key.size) (hA0 : beAt key (m + 2) 20 ≠ 0)
    (hNb : N < 2 ^ 16) (hs : a + 3 + N ≤ signature.size)
    (hreads : ReadsAs state start)
    (hp : 482 ≤ p) (hp2 : p < 2 ^ 32) (hsize : 512 ≤ size) (hsp : size ≤ p + 64)
    (htop : p + 238 + 20 + N + 64 ≤ top)
    (hg : 20000 + need + (need / 63 + 1 + 64 * (600 + memoryGasCost top)) +
      memoryGasCost top ≤ gas + memoryGasCost size) (hgw : gas < 2 ^ 256) :
    HoareOn fork RunsBoth (ToMember message start need)
      (Known CODE message 1307 (verifiesStack N 20 i s a m dg c t signature.size (sdOf key) hash
        key.size) size [(64, wordBytes (w p))] gas state substate rd)
      (CheckEnd (message := message) start
        (signs (verifierAnswers message start) (slice key (m + 2) (m + 2 + 20)) dg
          (slice signature (a + 3) (a + 3 + N))) gas need p size 20 N
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + 20) dg c t signature.size (sdOf key) hash
          key.size)) := by
  have e20 : beAt message.data (m + 134) 20 = beAt key (m + 2) 20 := by
    rw [hdata, show m + 134 = 132 + (m + 2) by omega, beAt_key key hash signature (by omega)]
  have hfitd : a + 3 + sdOf key + N ≤ message.data.size := by
    have hsz := size_verifyCalldata key hash signature
    have hpad := le_padded signature.size
    have hsd : sdOf key = 4 + sigOffset key + 32 := by unfold sdOf sigOffset; omega
    rw [hdata]; omega
  have hgr := growth_le (size := size) (e := p + 32) (top := top) (memSize_le (by omega) (by omega))
  have hcost : ADDRESS_COST = 6600 := rfl
  have hsig := slice_sig (key := key) (hash := hash) (p := a + 3) (N := N) hs
  have hck := signs_address (answers := verifierAnswers message start) (dg := dg)
    (sig := slice signature (a + 3) (a + 3 + N)) hk
  refine on_member_of_precompile (HoareOn.consequence (address_on hfork hpre
    (codeHash_of_readsAs hreads hcode1) hdepth hb e20 hA0 hNb hfitd (p := p) (by omega)
    (by omega) (by omega) (gas := gas) (by omega) hgw) (fun _ h => h) ?_)
  rintro evm (⟨heq, g, st, sub, rd', hg1, hg2, hr, hk'⟩ | ⟨hne, st, sub, hr, hret⟩)
  · rw [hdata, hsig] at heq
    refine .inl ⟨by rw [hck, heq]; exact decide_eq_true rfl, g, p, size, st, sub, rd',
      hr.trans hreads, hg1, by omega, Nat.le_refl _, by omega, Nat.le_refl _, hsp, ?_⟩
    rw [show m + 2 + 20 = m + 22 by omega]
    exact hk'
  · rw [hdata, hsig] at hne
    exact .inr ⟨by rw [hck, decide_eq_false hne], st, sub, hr.trans hreads, hret⟩

/-- The check of a member of `L` bytes, longer than 20, against the entry of `N` bytes at byte
`a + 3` of the signature, whose verifier `beAt key (m + 2) 20` settles with `need` gas on the call
data of `verify` with the rest of the member, `dg` and the entry. -/
theorem check_long (hfork : .shapella ≤ fork) {start state : TransactionState}
    {substate : Substate} {rd : ByteArray} {key signature : ByteArray} {hash need top : Nat}
    (hdata : message.data = verifyCalldata key hash signature)
    (hdepth : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    {N L i s a m c t dg p size gas : Nat}
    (hb : HeadBounds i s a m c t signature.size (sdOf key) key.size dg)
    (h20 : 20 < L) (hLb : L < 2 ^ 16) (hk : m + 2 + L ≤ key.size)
    (hNb : N < 2 ^ 16) (hs : a + 3 + N ≤ signature.size)
    (hsettle : VerifierSettles message start (beAt key (m + 2) 20)
      (verifyCalldata (slice (slice key (m + 2) (m + 2 + L)) 20 L) dg
        (slice signature (a + 3) (a + 3 + N))) need)
    (hreads : ReadsAs state start)
    (hp : 482 ≤ p) (hp2 : p + 2 ^ 18 < 2 ^ 32) (hsp : size ≤ p + 64)
    (htop : p + 238 + L + N + 64 ≤ top)
    (hg : 20000 + need + (need / 63 + 1 + 64 * (600 + memoryGasCost top)) +
      memoryGasCost top ≤ gas + memoryGasCost size) (hgw : gas < 2 ^ 256) :
    HoareOn fork RunsBoth (ToMember message start need)
      (Known CODE message 1307 (verifiesStack N L i s a m dg c t signature.size (sdOf key) hash
        key.size) size [(64, wordBytes (w p))] gas state substate rd)
      (CheckEnd (message := message) start
        (signs (verifierAnswers message start) (slice key (m + 2) (m + 2 + L)) dg
          (slice signature (a + 3) (a + 3 + N))) gas need p size L N
        (headStack (i + 1) (s + 1) (a + 3 + N) (m + 2 + L) dg c t signature.size (sdOf key) hash
          key.size)) := by
  have e20 : beAt message.data (m + 134) 20 = beAt key (m + 2) 20 := by
    rw [hdata, show m + 134 = 132 + (m + 2) by omega, beAt_key key hash signature (by omega)]
  obtain ⟨hq0, -, -, hsz0, -⟩ := encode_bounds size p L N hLb hNb
  obtain ⟨hqL, hsq⟩ := encode_top (L := L) (N := N) (by omega) hsp
  have hec := encodeCost_le (size := size) (p := p) hLb hNb
  have hm1 := memoryGasCost_mono hsz0
  have hm2 := memoryGasCost_mono (show encodeSize size p L N ≤ top by omega)
  have hgr := growth_le (size := encodeSize size p L N) (e := encodeEnd p L N + 32) (top := top)
    (memSize_le (by omega) (by omega))
  have hlong : longGas size p L N need ≤ gas := by
    unfold longGas callGas
    omega
  refine on_member_of_verifier (HoareOn.consequence (long_on_spec hfork hdata hdepth hb h20 hLb
    hNb hk hs hp (by omega) (by omega) hreads (by rw [e20]; exact hsettle) hlong hgw)
    (fun _ h => h) ?_)
  rintro evm (⟨hA, g, st, sub, rd', hg1, hg2, hr, hk'⟩ | ⟨hA, st, sub, hr, hret⟩)
  · unfold longCost at hg2
    exact .inl ⟨hA, g, encodeEnd p L N, encodeSize size p L N, st, sub, rd', hr, hg1,
      by omega, hq0, hqL, hsz0, hsq, hk'⟩
  · exact .inr ⟨by simpa using hA, st, sub, hr, hret⟩

end CompositeKeyVerifier.Exact
