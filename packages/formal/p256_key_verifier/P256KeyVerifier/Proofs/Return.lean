import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Proofs.Shapes

/-!
# The return of the result word

From the ternary at the end of `verify` (`0x143`), with the result `b` on top of the body's stack
and the free memory pointer `p` the only fact of memory, the code writes `0x024ad318` (when `b`) or
`0xffffffff` in the high four bytes of the word at `p` and returns that word, `resultWord b`, with
no other effect. `returns` is a triple over steps monotone in gas, so that it gives both a run
with enough gas and, by `BytecodeLogic`'s `any_of`, a run from any gas.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- The size that the code computes for the returned word. -/
theorem sub_add_32 (p : Nat) : sub (add (32#256) (w p)) (w p) = w 32 := by
  apply BitVec.eq_of_toNat_eq
  simp only [sub, add, w, BitVec.toNat_sub, BitVec.toNat_add, BitVec.toNat_ofNat]
  omega

/-- The RETURN at `0x74` of the word that the code wrote at `p`. -/
theorem return_word {p size g : Nat} {X : U256} (hp : p < 2 ^ 64) :
    HoareGA fork (Known CODE message 116 [w p, sub (add (32#256) (w p)) (w p), w 38458136] size
        [(p, wordBytes X), (64, wordBytes (w p))] g state substate rd)
      (fun evm => evm.running = false ∧ evm.error = none ∧ evm.output = wordBytes X ∧
        evm.state = state ∧ evm.substate = substate) := by
  rw [sub_add_32 p]
  refine Triple.consequence (return_knownGA (out := wordBytes X)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [w_toNat (by omega)]; exact List.mem_cons_self ..)
    (by rw [size_wordBytes, w_toNat (by decide)]))
    (fun _ h => h) ?_
  rintro evm ⟨h1, -, h2, h3, -, h5, h6⟩
  exact ⟨h1, h2, h3, h5, h6⟩

/- About 40 steps on each side of the ternary, each normalized by `simp`: past the default
budget. -/
set_option maxHeartbeats 2000000 in
/-- From `0x143`, the code returns `resultWord b`, with no error, the state and the substate
unchanged, at a cost of at most `200` gas and the growth of memory to `p + 32` bytes. -/
theorem returns {b : Bool} {y x sigLen sigOff hash keyLen keyOff p size g : Nat}
    (hp : 0x80 ≤ p) (hp' : p < 2 ^ 64) (hg : 200 + growth size (p + 32) ≤ g) :
    HoareGA fork (Known CODE message 0x143
        (localsStack (boolNat b) y x sigLen sigOff hash keyLen keyOff) size [(64, wordBytes (w p))]
        g state substate rd)
      (fun evm => evm.running = false ∧ evm.error = none ∧ evm.output = resultWord b ∧
        evm.state = state ∧ evm.substate = substate) := by
  cases b <;> simp only [localsStack, argsStack, boolNat] <;> ggow [hp, hp'] <;>
    refine Triple.consequence (return_word hp') (fun _ h => h) ?_ <;>
    rintro evm ⟨h1, h2, h3, h4, h5⟩ <;> refine ⟨h1, h2, ?_, h4, h5⟩ <;>
    rw [h3, wordBytes_w (by decide)] <;> rfl

end P256KeyVerifier
