import BytecodeLogic.Modular
import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Proofs.Shapes

/-!
# The public key decoder and the P-256 curve equation
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

local macro "key_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

/-- Both coordinates in range take the long path through both short circuits. -/
def CURVE_GAS : Nat := 193

/-- The decoder pays 80 before the curve check and 28 after it. -/
def KEY_GAS : Nat := 80 + CURVE_GAS + 28

private theorem rhs_word {x : Nat} (hx : x < 2 ^ 256) :
    addmod (mulmod (addmod (mulmod (w x) (w x) (w P)) (w A) (w P)) (w x) (w P))
      (w B) (w P) = w ((x * x * x + A * x + B) % P) := by
  have hp : 0 < P := by decide
  have hb : P < 2 ^ 256 := by decide
  have bound (z : Nat) := Nat.lt_trans (Nat.mod_lt z hp) hb
  rw [mulmod_w hx hx hp hb, addmod_w (bound _) (by decide) hp hb,
    mulmod_w (bound _) hx hp hb, addmod_w (bound _) (by decide) hp hb]
  simp only [Nat.mod_add_mod, Nat.mod_mul_mod, Nat.add_mul]

-- The two short circuits share the modular arithmetic and branch into three return paths.
set_option maxHeartbeats 2400000 in
/-- `isValidPublicKey` at `0x37f`, from `decodePublicKey` (return `0x1cc`) or from the branch of a
64-byte signature (return `0x35d`). -/
theorem curve_block (hfork : .fusaka ≤ fork) {x y ret size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hx : x < 2 ^ 256) (hy : y < 2 ^ 256) (hret : ret = 0x1cc ∨ ret = 0x35d)
    (hroom : rest.length + 15 ≤ 1024) (hg : CURVE_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x37f (w y :: w x :: w ret :: rest) size facts g state substate rd)
      (fun evm => ∃ g', g - CURVE_GAS ≤ g' ∧
        Known CODE message ret (w (boolNat (curve x y)) :: rest) size facts g' state substate rd
          evm) := by
  unfold CURVE_GAS at hg
  key_until 1177
  have hp : 0 < P := by decide
  have hb : P < 2 ^ 256 := by decide
  have hl := Nat.lt_trans (Nat.mod_lt (y * y) hp) hb
  have hr := Nat.lt_trans (Nat.mod_lt (x * x * x + A * x + B) hp) hb
  change Triple _ (Known CODE message 1177
    (w P :: addmod (mulmod (addmod (mulmod (w x) (w x) (w P)) (w A) (w P))
      (w x) (w P)) (w B) (w P) :: mulmod (w y) (w y) (w P) :: 0 :: w y :: w x ::
      w ret :: rest) size facts (g - 97) state substate rd) _
  rw [rhs_word hx, mulmod_w hy hy hp hb]
  have pval : P =
      115792089210356248762697446949407573530086143415290314195533631308867097853951 := rfl
  unfold CURVE_GAS curve
  rw [pval] at hl hr ⊢
  simp only [Nat.add_assoc] at hr ⊢
  by_cases h1 : x < P
  · by_cases h2 : y < P
    · rw [pval] at h1 h2
      key_until 1242
      rw [equal_w hl hr, ite_w]
      simp only [h1, h2, true_and, boolNat, decide_eq_true_eq]
      rcases hret with rfl | rfl <;> gstep <;>
        exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩
    · rw [pval] at h1 h2
      simp only [h2, false_and, and_false, decide_false, boolNat, Bool.false_eq_true, ite_false]
      key_until 1242
      rcases hret with rfl | rfl <;> gstep <;>
        exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩
  · rw [pval] at h1
    simp only [h1, false_and, decide_false, boolNat, Bool.false_eq_true, ite_false]
    key_until 1242
    rcases hret with rfl | rfl <;> gstep <;>
      exact Triple.of_imp fun _ h => ⟨_, by omega, h⟩

-- The two decoder paths include two calldata reads and a call to the curve block.
set_option maxHeartbeats 1500000 in
/-- `decodePublicKey` at `0x19f`, called from `0x7e` with the return address `0x83`: the
coordinates and whether the key is 64 bytes on the curve. No call, no memory. -/
theorem key_block (hfork : .fusaka ≤ fork) {kL kO size g : Nat} {rest : List U256}
    {facts : List (Nat × ByteArray)} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hkL : kL < 2 ^ 64) (hkO : kO < 2 ^ 64)
    (hroom : rest.length + 21 ≤ 1024) (hg : KEY_GAS ≤ g) :
    HoareGA fork
      (Known CODE message 0x19f (w kL :: w kO :: 131#256 :: rest) size facts g state substate rd)
      (fun evm => ∃ g', g - KEY_GAS ≤ g' ∧
        Known CODE message 0x83
          (w (boolNat (keyOk message.data kL kO)) :: w (keyY message.data kL kO) ::
            w (keyX message.data kL kO) :: rest)
          size facts g' state substate rd evm) := by
  unfold KEY_GAS at hg ⊢
  by_cases h : kL = 64
  · subst kL
    key_until 895
    cnorm []
    refine Triple.seq (curve_block (ret := 460) hfork (beAt32_lt _ _) (beAt32_lt _ _)
      (.inl rfl) (by simp only [List.length_cons]; omega) (by omega)) ?_
    refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
    have hgas : 28 ≤ g' := by omega
    key_until 131
    simp only [keyOk, keyX, keyY, ite_true, decide_true, Bool.true_and]
    exact Triple.of_imp fun _ hk => ⟨_, by omega, hk⟩
  · simp only [keyOk, keyX, keyY, h, ite_false, decide_false, Bool.false_and, boolNat,
      Bool.false_eq_true]
    key_until 131
    exact Triple.of_imp fun _ hk => ⟨_, by omega, hk⟩

end P256KeyVerifier
