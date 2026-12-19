import P256KeyVerifier.Proofs.Steps
import BytecodeLogic.Mstore8
import BytecodeLogic.Unnamed

/-!
# Base64 alphabet reads

Each read ends on the selected character. Only that byte reaches the output.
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


private theorem alphabet_read {v : Nat} (hlt : pc < CODE.size) (hop : CODE[pc] = 0x51)
    (ht : (31, BASE64URL) ∈ facts) (hs : 96 ≤ size) (hg : 3 ≤ g) :
    HoareGA fork (Known CODE message pc (w (v % 64) :: rest) size facts g state substate rd)
      (fun e => ∃ x : U256, UInt8.ofNat x.toNat = base64Char v ∧
        Known CODE message (pc + 1) (x :: rest) size facts (g - 3) state substate rd e) := by
  intro e h
  obtain ⟨e', hr, x, hk⟩ := mload_insideGA (p := v % 64) (by omega) hlt hop (by omega) hg e h
  refine ⟨e', hr, x, ?_, hk.1, hk.2.1, hk.2.2.1, fun q hq =>
    hk.2.2.2 q (List.mem_cons_of_mem _ hq)⟩
  have hx : Holds e'.memory (v % 64) (wordBytes x) := hk.2.2.2 _ List.mem_cons_self
  have hb : Holds e'.memory 31 BASE64URL := hk.2.2.2 _ (List.mem_cons_of_mem _ ht)
  have he := low_read (i := v % 64) (n := 1) hx hb (by decide) (by omega)
    (by change _ ≤ 64; omega)
  rw [beAt_one] at he
  exact UInt8.toNat_inj.mp he

private theorem alphabet_store {i : Nat} {x : U256} {b : UInt8}
    (hlt : pc < CODE.size) (hop : CODE[pc] = 0x53) (hx : UInt8.ofNat x.toNat = b)
    (hi : i < 4) (hs : 96 ≤ size) (hg : 3 ≤ g)
    (ha : ∀ q ∈ facts, q.1 + q.2.size ≤ i ∨ i + 1 ≤ q.1) :
    HoareGA fork (Known CODE message pc (w i :: x :: rest) size facts g state substate rd)
      (Known CODE message (pc + 1) rest size ((i, ⟨#[b]⟩) :: facts)
        (g - 3) state substate rd) := by
  have hw := w_toNat (n := i) (by omega)
  have h := mstore8_inGA (message := message) (start := w i) (value := x) (rest := rest)
    (facts := facts) (state := state) (substate := substate) (returnData := rd)
    (size := size) hlt hop (by omega) hg
  rw [hw, hx, keep_apart ha] at h
  exact h

/-- The four characters before truncation. -/
def quartet (v : Nat) : ByteArray :=
  ⟨#[base64Char (v / 2 ^ 18), base64Char (v / 2 ^ 12), base64Char (v / 2 ^ 6), base64Char v]⟩

-- Four groups of stack instructions with distinct immediate operands.
set_option maxHeartbeats 1500000 in
/-- The four alphabet lookups and byte stores at 0x55f through 0x586. -/
theorem base64_lookup (hfork : .fusaka ≤ fork) {v : Nat} {x : U256}
    (hx : x.toNat % 256 ^ 3 = v) (hs : 96 ≤ size) (hg : 89 ≤ g)
    (hr : rest.length + 4 ≤ 1024) (ht : (31, BASE64URL) ∈ facts)
    (ha : ∀ q ∈ facts, 4 ≤ q.1) :
    HoareGA fork (Known CODE message 0x55f (x :: rest) size facts g state substate rd)
      (Known CODE message 0x587 (x :: rest) size ((0, quartet v) :: facts)
        (g - 89) state substate rd) := by
  gstep; gstep; gstep; gstep; gstep
  have h0 := six_bits (k := 18) hx (by decide)
  rw [h0]
  refine Triple.seq (alphabet_read (v := v / 2 ^ 18)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by exact ht) hs (by omega)) ?_
  rintro e0 ⟨y0, hy0, he0⟩
  revert he0 e0
  gstep
  refine Triple.seq (alphabet_store (i := 0) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hy0 (by decide) hs (by omega) ?_) ?_
  · intro q hq
    right
    have := ha q hq
    omega
  gstep; gstep; gstep; gstep; gstep
  have h1 := six_bits (k := 12) hx (by decide)
  rw [h1]
  refine Triple.seq (alphabet_read (v := v / 2 ^ 12)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; exact ht) hs (by omega)) ?_
  rintro e1 ⟨y1, hy1, he1⟩
  revert he1 e1
  gstep
  refine Triple.seq (alphabet_store (i := 1) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hy1 (by decide) hs (by omega) ?_) ?_
  · intro q hq
    simp only [List.mem_cons] at hq
    rcases hq with rfl | hq
    · left; simp only [size_byte]; omega
    right
    have := ha q hq
    omega
  gstep; gstep; gstep; gstep; gstep
  have h2 := six_bits (k := 6) hx (by decide)
  rw [h2]
  refine Triple.seq (alphabet_read (v := v / 2 ^ 6)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; right; exact ht) hs (by omega)) ?_
  rintro e2 ⟨y2, hy2, he2⟩
  revert he2 e2
  gstep
  refine Triple.seq (alphabet_store (i := 2) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hy2 (by decide) hs (by omega) ?_) ?_
  · intro q hq
    simp only [List.mem_cons] at hq
    rcases hq with rfl | rfl | hq
    · left; simp only [size_byte]; omega
    · left; simp only [size_byte]; omega
    right
    have := ha q hq
    omega
  gstep; gstep; gstep
  have h3 := six_bits (k := 0) hx (by decide)
  simp [bitwiseShr] at h3
  rw [h3]
  refine Triple.seq (alphabet_read (v := v)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; right; right; exact ht) hs (by omega)) ?_
  rintro e3 ⟨y3, hy3, he3⟩
  revert he3 e3
  gstep
  refine Triple.seq (alphabet_store (i := 3) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hy3 (by decide) hs (by omega) ?_) ?_
  · intro q hq
    simp only [List.mem_cons] at hq
    rcases hq with rfl | rfl | rfl | hq
    · left; simp only [size_byte]; omega
    · left; simp only [size_byte]; omega
    · left; simp only [size_byte]; omega
    right
    have := ha q hq
    omega
  refine Triple.of_imp fun e hk => ?_
  simp only [Nat.sub_sub] at hk
  refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · unfold quartet
    apply join_four_bytes
    · exact hk.2.2.2 _ (by right; right; right; left)
    · exact hk.2.2.2 _ (by right; right; left)
    · exact hk.2.2.2 _ (by right; left)
    · exact hk.2.2.2 _ List.mem_cons_self
  · exact hk.2.2.2 _ (by simp [hq])

end P256KeyVerifier
