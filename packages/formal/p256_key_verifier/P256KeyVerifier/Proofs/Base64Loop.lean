import P256KeyVerifier.Proofs.Base64Step

/-!
# The Base64 loop

There are three bytes per iteration, with one trailing zero. The last iteration keeps
three of its four characters. The output ends at the same address for every suffix.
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

def input (l : List UInt8) : ByteArray := ⟨(l ++ [0]).toArray⟩
def output (l : List UInt8) : ByteArray := ⟨(base64url.go l).toArray⟩

theorem input_size (l : List UInt8) : (input l).size = l.length + 1 := by
  simp [input, ByteArray.size]

private theorem split_input (a b c : UInt8) (l : List UInt8) :
    input (a :: b :: c :: l) = (⟨#[a, b, c]⟩ : ByteArray) ++ input l := by
  apply ByteArray.ext
  apply Array.toList_inj.mp
  simp [input]

private theorem split_output (a b c : UInt8) (l : List UInt8) :
    output (a :: b :: c :: l) =
      quartet (beAt (input (a :: b :: c :: l)) 0 3) ++ output l := by
  rw [split_input, beAt_append_left (by exact Nat.le_refl 3), beAt_three_bytes]
  apply ByteArray.ext
  apply Array.toList_inj.mp
  simp [output, base64url.go, quartet]

private theorem last_output (a b : UInt8) :
    quartet (beAt (input [a, b]) 0 3) = output [a, b] ++ (⟨#[base64Char
      (a.toNat * 2 ^ 16 + b.toNat * 2 ^ 8)]⟩ : ByteArray) := by
  change quartet (beAt ⟨#[a, b, 0]⟩ 0 3) = _
  rw [beAt_three_bytes]
  apply ByteArray.ext
  apply Array.toList_inj.mp
  simp [output, base64url.go, quartet]

/-- The suffix with two real bytes uses one fewer character than a full group. -/
theorem output_size {l : List UInt8} {n : Nat} (hl : l.length + 1 = 3 * (n + 1)) :
    (output l).size = 4 * n + 3 := by
  induction n generalizing l with
  | zero =>
    match l with
    | [a, b] => rw [output, base64url.go]; rfl
    | [] | [_] | _ :: _ :: _ :: _ => simp at hl
  | succ n ih =>
    match l with
    | a :: b :: c :: l =>
      simp only [List.length_cons] at hl
      rw [split_output, ByteArray.size_append, ih (by omega)]
      change 4 + _ = _
      omega
    | [] | [_] | [_, _] => simp at hl ; omega

-- The induction composes exact stack and memory facts at both branch destinations.
set_option maxHeartbeats 1200000 in
/-- Encode a suffix of the input, leaving all facts below the output in place. -/
theorem loop (hfork : .fusaka ≤ fork) {a endPtr f stop : Nat} {x : U256}
    (hr : rest.length + 14 ≤ 1024) (he : endPtr + 32 < 2 ^ 255)
    {n d p : Nat} {l : List UInt8} (hl : l.length + 1 = 3 * (n + 1))
    (hend : p + 4 * (n + 1) = endPtr) (hd : d + (l.length + 1) = stop)
    (hs : 96 ≤ size) (hds : stop + 32 ≤ size) (hdp : stop + 32 ≤ p)
    (ht : (31, BASE64URL) ∈ facts) (ha : ∀ q ∈ facts, 4 ≤ q.1 ∧ q.1 + q.2.size ≤ p)
    (hg : 159 * (n + 1) + growth size (endPtr + 28) ≤ g) :
    HoareGA fork (Known CODE message 0x556 (stack x a endPtr p f d rest) size
        ((d + 32, input l) :: facts) g state substate rd)
      (Known CODE message 0x599 (stack x a endPtr endPtr f stop rest)
        (memSize size (endPtr + 28)) ((p, output l) :: facts)
        (g - (159 * (n + 1) + growth size (endPtr + 28))) state substate rd) := by
  induction n generalizing d p l size facts g
  all_goals
    intro e h
    have hm := h.2.2.1
    have hcost := growth_pair (a := p + 32) (b := endPtr + 28) hm (by omega)
    obtain ⟨mid, hr₁, hk⟩ := step hfork (b := input l) hr (by omega) hs
      (by omega) (by omega) (by omega) List.mem_cons_self (by rw [input_size]; omega)
      (List.mem_cons_of_mem _ ht) (by
        intro q hq
        rcases List.mem_cons.mp hq with rfl | hq
        · simp only [input_size]; omega
        · exact ha q hq) (by omega) e h
  case zero =>
    rw [ite_eq_right (by omega), show p + 4 = endPtr by omega, show d + 3 = stop by omega,
      show p + 32 = endPtr + 28 by omega] at hk
    refine ⟨mid, hr₁, hk.1, hk.2.1, hk.2.2.1, ?_⟩
    intro q hq
    rcases List.mem_cons.mp hq with rfl | hq
    · match l with
      | [u, v] =>
        have hv : Holds mid.memory p (quartet (beAt (input [u, v]) 0 3)) :=
          hk.2.2.2 _ List.mem_cons_self
        rw [last_output] at hv
        exact hv.left
      | [] | [_] | _ :: _ :: _ :: _ => simp at hl
    · exact hk.2.2.2 _ (by right; right; exact hq)
  case succ n ih =>
    rw [ite_eq_left (by omega)] at hk
    match l with
    | [] | [_] | [_, _] => simp at hl; omega
    | u :: v :: t :: l =>
      simp only [List.length_cons] at hl hd
      let chars := quartet (beAt (input (u :: v :: t :: l)) 0 3)
      have hsz : chars.size = 4 := rfl
      have hmem : Holds mid.memory (d + 32) (input (u :: v :: t :: l)) :=
        hk.2.2.2 _ (by right; left)
      rw [split_input] at hmem
      have hnext : Holds mid.memory (d + 3 + 32) (input l) := by
        rw [show d + 3 + 32 = d + 32 + 3 by omega]
        exact hmem.right
      have hle := le_memSize size (p + 32)
      obtain ⟨after, hr₂, hout⟩ := ih (d := d + 3) (p := p + 4) (l := l)
        (facts := (p, chars) :: facts) (size := memSize size (p + 32))
        (g := g - (159 + growth size (p + 32))) (by omega) (by omega) (by omega)
        (by omega) (by omega) (by omega) (List.mem_cons_of_mem _ ht)
        (by
          intro q hq
          rcases List.mem_cons.mp hq with rfl | hq
          · simp only [hsz]; omega
          · have := ha q hq; omega)
        (by omega) mid ⟨hk.1, hk.2.1, hk.2.2.1, by
          intro q hq
          rcases List.mem_cons.mp hq with rfl | hq
          · exact hnext
          rcases List.mem_cons.mp hq with rfl | hq
          · exact hk.2.2.2 _ List.mem_cons_self
          · exact hk.2.2.2 _ (by right; right; exact hq)⟩
      rw [memSize_grow hm (by omega), show
        g - (159 + growth size (p + 32)) -
          (159 * (n + 1) + growth (memSize size (p + 32)) (endPtr + 28)) =
          g - (159 * (n + 1 + 1) + growth size (endPtr + 28)) by omega] at hout
      refine ⟨after, hr₁.trans hr₂, hout.1, hout.2.1, hout.2.2.1, ?_⟩
      intro q hq
      rcases List.mem_cons.mp hq with rfl | hq
      · have hc : Holds after.memory p chars := hout.2.2.2 _ (by right; left)
        simp only [split_output]
        exact hc.append (hout.2.2.2 _ List.mem_cons_self)
      · exact hout.2.2.2 _ (by right; right; exact hq)

end Base64
end P256KeyVerifier
