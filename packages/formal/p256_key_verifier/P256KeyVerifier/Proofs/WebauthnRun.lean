import P256KeyVerifier.Proofs.WebauthnStart
import P256KeyVerifier.Proofs.Probe
import P256KeyVerifier.Proofs.PasskeyLayout

/-!
# The two returns through the shared epilogue

Each invocation drops eight words. The inner return jumps back to the same instruction.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {rd : ByteArray} {size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)} {h r s x y : Nat}

/-- The result replaces the eight WebAuthn arguments and the return address. -/
theorem webauthn_run_exit {v : U256} {t : Nat} (hg : 31 ≤ g) :
    HoareGA fork (Known CODE message 0x33b (v :: webArgs h r s x y t rest)
      size facts g state substate rd)
      (Known CODE message 0x33b (v :: rest) size facts (g - 31) state substate rd) := by
  unfold webArgs
  iterate 12 gstep
  exact Triple.of_imp fun _ hk => hk

/-- The outer return restores the locals of the verifier. -/
theorem passkey_run_exit {v : U256} {n off e kL kO : Nat} (hg : 31 ≤ g) :
    HoareGA fork (Known CODE message 0x33b (v :: passkeyReturn e y x n off h kL kO)
      size facts g state substate rd)
      (Known CODE message 0xa4 (v :: localsStack 1 y x n off h kL kO)
        size facts (g - 31) state substate rd) := by
  unfold passkeyReturn localsStack argsStack
  iterate 12 gstep
  exact Triple.of_imp fun _ hk => hk

/-- The challenge pointer suffices for the result on the empty-tail path. -/
theorem webauthn_run_empty {l t : Nat} (hs : size ≤ passkeyFmp l t + 63) :
    FreeMemory (memoryTop (66 + l + t)) (memSize size (challengeAt l t))
      [(64, wordBytes (w (challengeAt l t)))] := by
  unfold memoryTop challengeAt passkeyFmp authAt CLIENT_DATA_AT padded at *
  refine ⟨_, by omega, by omega, memSize_le (by omega) (by omega), rfl⟩

/-- The struct allocation and all prior allocations fit under the final memory bound. -/
theorem webauthn_run_growth {l t : Nat} (hm : size % 32 = 0) :
    growth size (soladyFmp l t) +
      growth (memSize size (soladyFmp l t)) (memoryTop (66 + l + t)) =
      growth size (memoryTop (66 + l + t)) := by
  apply growth_add hm
  unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT memoryTop padded
  omega

/-- The unused expansion budget at either Solady return pays for a later probe. -/
theorem webauthn_run_reserve {l t : Nat} (hm : size % 32 = 0)
    (hf : FreeMemory (memoryTop (66 + l + t))
      (memSize (memSize size (soladyFmp l t + 107)) (soladyFmp l t + 108 + 160)) facts) :
    let m := soladyFmp l t
    let n := memSize size (m + 107)
    let top := memoryTop (66 + l + t)
    growth size (m + 107) + growth n top = growth size top ∧
      growth n (m + 108 + 160) + growth (memSize n (m + 108 + 160)) top = growth n top := by
  obtain ⟨_, _, _, limit, _⟩ := hf
  have room := Nat.le_trans (le_memSize' _ _) limit
  exact ⟨growth_add hm (by omega), growth_add (memSize_mod hm) room⟩

end P256KeyVerifier
