import P256KeyVerifier.Proofs.Base64Lookup

/-!
# One iteration of the Base64 loop

The input word ends with three bytes at the cursor. The scratch word begins with their
four characters. The output store advances four bytes even though it writes a whole word.
-/

namespace P256KeyVerifier

open BytecodeLogic
open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray} {pc size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}


namespace Base64

def stack (x : U256) (a endPtr p f d : Nat) (tail : List U256) : List U256 :=
  x :: w a :: w endPtr :: w p :: 44#256 :: 32#256 :: w f :: 1#256 :: 1#256 :: w d :: tail

/-- The output word carries all four characters, including the final padding character. -/
private theorem scratch {v : Nat} (hs : 96 ≤ size) (hg : 3 ≤ g) :
    HoareGA fork (Known CODE message 0x589 (0 :: rest) size ((0, quartet v) :: facts)
        g state substate rd)
      (fun e => ∃ y, Holds (wordBytes y) 0 (quartet v) ∧
        Known CODE message 0x58a (y :: rest) size facts (g - 3) state substate rd e) := by
  intro e h
  obtain ⟨e', hr, y, hk⟩ := mload_insideGA (p := 0) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) hg e h
  have hw : Holds e'.memory 0 (wordBytes y) := hk.2.2.2 _ List.mem_cons_self
  have hq : Holds e'.memory 0 (quartet v) := hk.2.2.2 _ (by right; left)
  refine ⟨e', hr, y, prefix_read hq hw ?_, hk.1, hk.2.1, hk.2.2.1,
    fun q hq => hk.2.2.2 q (by right; right; exact hq)⟩
  rw [size_wordBytes]
  change 4 ≤ 32
  decide

-- The two branches share the stack and memory but have different program counters.
set_option maxHeartbeats 1500000 in
/-- One step from 0x556 to the next iteration or to the restore at 0x599. -/
theorem step (hfork : .fusaka ≤ fork) {a endPtr p f d : Nat} {x : U256} {b : ByteArray}
    (hr : rest.length + 14 ≤ 1024) (hd : d + 35 ≤ size) (hs : 96 ≤ size)
    (hu : d + 35 < 2 ^ 256) (hp : p + 32 < 2 ^ 255) (he : endPtr < 2 ^ 256)
    (hb : (d + 32, b) ∈ facts) (hl : 3 ≤ b.size) (ht : (31, BASE64URL) ∈ facts)
    (ha : ∀ q ∈ facts, 4 ≤ q.1 ∧ q.1 + q.2.size ≤ p)
    (hg : 159 + growth size (p + 32) ≤ g) :
    HoareGA fork (Known CODE message 0x556 (stack x a endPtr p f d rest) size facts
        g state substate rd)
      (Known CODE message (if p + 4 < endPtr then 0x556 else 0x599)
        (stack x a endPtr (p + 4) f (d + 3) rest) (memSize size (p + 32))
        ((p, quartet (beAt b 0 3)) :: facts) (g - (159 + growth size (p + 32)))
        state substate rd) := by
  unfold stack
  gstep; gstep; gstep; gstep; gstep; gstep; gstep
  rw [add_w]
  refine Triple.seq (mload_insideGA (p := d + 3) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) (by omega)) ?_
  rintro e ⟨z, hk⟩
  have hz : Holds e.memory (d + 3) (wordBytes z) := hk.2.2.2 _ List.mem_cons_self
  have hlow := low_read (i := 0) (n := 3) hz
    (show Holds e.memory (d + 32) b from hk.2.2.2 _ (by right; exact hb))
    (by decide) (by omega) hl
  have hk' := Known.weaken_facts (facts' := facts) hk (fun _ h => List.mem_cons_of_mem _ h)
  clear hk hz
  revert hk' e
  refine Triple.seq (base64_lookup hfork hlow hs (by omega) (by simp; omega) ht
    (fun q hq => (ha q hq).1)) ?_
  gstep; gstep
  refine Triple.seq (scratch hs (by omega)) ?_
  rintro e ⟨y, hy, hk⟩
  revert hk e
  gstep
  refine Triple.seq (mstore_wGA (p := p) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega)) ?_
  rw [keep_apart (fun q hq => Or.inl (ha q hq).2)]
  gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep
  rw [add_w, lessThan_w (by omega) he]
  have hgas : 120 + (3 + (growth size (p + 32) + 36)) = 159 + growth size (p + 32) := by
    omega
  split <;> gstep <;> rw [hgas] <;> refine Triple.of_imp fun e hk => ?_ <;>
    refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩ <;> intro q hq <;>
    rcases List.mem_cons.mp hq with rfl | hq
  all_goals first
    | exact prefix_hold (p := p) (hk.2.2.2 (p, wordBytes y) List.mem_cons_self) hy
    | exact hk.2.2.2 _ (List.mem_cons_of_mem _ hq)

end Base64
end P256KeyVerifier
