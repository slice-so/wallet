import BytecodeLogic.PrecompileCall
import BytecodeLogic.Memory

namespace BytecodeLogic

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}

/-- The STATICCALL to ECRECOVER, from any gas. -/
theorem recoverStaticcall {code : ByteArray} {pc : Nat} (hlt : pc < code.size)
    (hb : code[pc] = 0xfa) (hfork : .shapella ≤ fork)
    (meets : Meets RunsPrecompile runChild)
    {message : Message fork} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {size : Nat} (hmem : 128 ≤ size) {G : U256} {rest : List U256}
    {g : Nat} {Q : Evm fork Nat → Prop}
    (ok : ∀ g st ss e, ReadsAs st state →
      Known code message (pc + 1) (1 :: rest) size
        (callFacts 64#256 32#256 (Precompiles.Ecrecover.compute input) facts)
        g st ss (Precompiles.Ecrecover.compute input) e → Safe bound runChild Q e)
    (fail : ∀ g st ss e, ReadsAs st state →
      Known code message (pc + 1) (0 :: rest) size facts g st ss .empty e →
        Safe bound runChild Q e)
    {evm : Evm fork Nat}
    (h : Known code message pc (G :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 :: rest) size
      facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  refine precompileCall_safe (to := 1) (a := 0) (n := w 128) (b := w 64) (k := w 32)
    (price := 3000) (input := input) (output := Precompiles.Ecrecover.compute input)
    meets hfork hlt hb ⟨hpre, hcode1⟩
    (by rw [address1_toNat]; exact isPrecompile_one) hin hsize hmem (by change 96 ≤ size; omega)
    (by rw [address1_toNat]; exact price_one)
    (by intro n h; rw [address1_toNat]; exact run_one_ok h) (fun g st ss e reads _ => ok g st ss e reads) fail h

/-- A full ECRECOVER result replaces exactly the word at byte 64. -/
theorem recoverCallFacts {out : ByteArray} (full : out.size = 32)
    (facts : List (Nat × ByteArray)) :
    callFacts 64#256 32#256 out facts = (64, out) :: facts.filter (Apart 64 32) := by
  have eq : out.extract 0 (min (32#256).toNat out.size) = out := by
    rw [full, show (32#256).toNat = 32 from rfl, Nat.min_self, ← full,
      ByteArray.extract_zero_size]
  unfold callFacts
  dsimp only
  rw [eq, full, ite_eq_right (by decide : (32 : Nat) ≠ 0)]
  rfl

/-- The STATICCALL to ECRECOVER, from any gas. -/
theorem recoverCallSafe {code : ByteArray} {pc : Nat} (hlt : pc < code.size)
    (hb : code[pc] = 0xfa) (hfork : .shapella ≤ fork)
    (meets : Meets RunsPrecompile runChild)
    {message : Message fork} {state : TransactionState} {substate : Substate} {rd : ByteArray}
    (hpre : message.txEnv.precompiles (toAddressMasked 1) = some (toAddressMasked 1))
    (hcode1 : (state.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH)
    {input : ByteArray} {facts : List (Nat × ByteArray)} (hin : (0, input) ∈ facts)
    (hsize : input.size = 128) {size : Nat} (hmem : 128 ≤ size) {G : U256} {rest : List U256}
    {g : Nat} {Q : Evm fork Nat → Prop}
    (h32 : (Precompiles.Ecrecover.compute input).size = 32 → ∀ g' state' substate' evm,
      ReadsAs state' state →
      Known code message (pc + 1) (1 :: rest) size
        ((64, Precompiles.Ecrecover.compute input) :: facts.filter (Apart 64 32)) g'
        state' substate' (Precompiles.Ecrecover.compute input) evm → Safe bound runChild Q evm)
    (h0 : ∀ (flag : U256) g' state' substate' evm, ReadsAs state' state →
      Known code message (pc + 1) (flag :: rest) size facts g' state' substate' .empty evm →
      Safe bound runChild Q evm)
    {evm : Evm fork Nat}
    (h : Known code message pc (G :: 1#256 :: 0 :: 128#256 :: 64#256 :: 32#256 :: rest) size
      facts g state substate rd evm) :
    Safe bound runChild Q evm := by
  refine recoverStaticcall hlt hb hfork meets hpre hcode1 hin hsize hmem ?_ (h0 0) h
  intro g st ss e reads hk
  rcases compute_size input with empty | full
  · rw [ByteArray.size_eq_zero_iff.mp empty] at hk
    exact h0 1 g st ss e reads hk
  · apply h32 full g st ss e reads
    rw [recoverCallFacts full] at hk
    exact hk

end BytecodeLogic
