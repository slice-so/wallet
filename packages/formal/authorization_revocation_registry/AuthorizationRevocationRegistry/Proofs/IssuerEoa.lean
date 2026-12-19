import AuthorizationRevocationRegistry.Proofs.IssuerCall

/-! # The signature of an issuer with no code, at any gas -/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate}

variable {g issuer id hash off : Nat} {sig : ByteArray}

/-- The reads agree with the decoded slice even when the tail has no padding. -/
theorem issuerEoaSafe (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets RunsPrecompile runner)
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hi : issuer < 2 ^ 160) (hh : hash < 2 ^ 256)
    (hd : message.data.size < 2 ^ 32) (hb : off + sig.size ≤ message.data.size)
    (he : slice message.data off (off + sig.size) = sig)
    (hp : PrecompileReady message state (toAddressMasked 1))
    (post : ∀ (gas : Nat) (st : TransactionState) (ss : Substate) (rd : ByteArray) next,
      ReadsAs st state → ss.logs = substate.logs → ecdsaAuthorizes issuer hash sig →
      Known CODE message 0x4bf
        [w hash, w sig.size, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        736 [(64, wordBytes (w 578))] gas st ss rd next → Safe bound runner Q next)
    (hk : Known CODE message 0x4f7 (0 :: 0 :: issuerTail issuer id hash off sig.size)
      576 [(64, wordBytes (w 546))] g state substate .empty e) : Safe bound runner Q e := by
  by_cases good : sig.size = 65 ∧ (beAt message.data (off + 64) 1 = 27 ∨
      beAt message.data (off + 64) 1 = 28) ∧ beAt message.data (off + 32) 32 ≤ HALF_ORDER
  · obtain ⟨len, v, s⟩ := good
    have read : ∀ j k, j + k ≤ 65 → beAt sig j k = beAt message.data (off + j) k := by
      intro j k h
      rw [← he, beAt_slice (by omega)]
    rw [len] at hk
    refine Safe.of_known (extra := 171) hk
      (issuerFields hf (by omega) rfl rfl rfl v s (by omega)) ?_
    intro n a ha
    refine Safe.of_known (extra := 178) ha
      (issuerInput hf hh (beAt32_lt _ _) (beAt32_lt _ _) (by omega) (by omega)) ?_
    intro gas b h
    refine issuerCallSafe hf meets hi hp ?_ h
    intro gas' st ss rd next same logs nz eq hnext
    apply post gas' st ss rd next same logs
    · refine ⟨len, ?_⟩
      dsimp only
      rw [read 0 32 (by decide), read 32 32 (by decide), read 64 1 (by decide), Nat.add_zero]
      exact ⟨v, s, nz, eq⟩
    · rwa [len]
  · exact Safe.of_any (any_of (cost := 500) (R := Failed) (fun _ _ h => h)
      (fun _ hg => issuerBadFields hf (by omega) (by omega) good hg))
      (fun _ h => Safe.of_failed h) ⟨_, hk⟩

end AuthorizationRevocationRegistry
