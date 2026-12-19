import AuthorizationRevocationRegistry.Proofs.WriteShapes

/-! # The storage update and both return sites of `_revoke`
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 Address)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState} {ss : Substate}
  {gas size p issuer id : Nat} {rd : ByteArray} {x y z : U256}

private theorem revokePack {old key : U256} {tail : List U256}
    (ht : tail.length ≤ 8) (hg : 15 ≤ gas) :
    HoareGA fork (Known CODE message 0x686
      (old :: key :: w 64 :: 0 :: w issuer :: w id :: w issuer :: tail)
      size [(64, wordBytes (w p))] gas state ss rd)
      (Known CODE message 0x6ac
        (key :: revokeWord old :: w 64 :: 0 :: w issuer :: w id :: w issuer :: tail)
        size [(64, wordBytes (w p))] (gas - 15) state ss rd) := by
  ggoto []

/-- The subroutine either encounters a forbidden SSTORE or reaches its final JUMP
with exactly one slot updated and the corresponding log appended. -/
theorem revokeCore (hf : .shapella ≤ fork) (hi : issuer < 2 ^ 160)
    (hid : id < 2 ^ 256) (hs : 96 ≤ size) {tail : List U256} (ht : tail.length ≤ 8)
    (hg : 3850 + storeGas fork ≤ gas) :
    HoareG fork (Known CODE message 0x655 (w id :: w issuer :: tail)
      size [(64, wordBytes (w p))] gas state ss rd)
      (fun e => (Stuck e ∧ ¬CanStore message state) ∨
        ∃ st ss' g, 60 ≤ g ∧ Revokes state st ss.logs (Substate.logs ss')
          message.currentTarget issuer id ∧
          Known CODE message 0x6d6 tail size [(64, wordBytes (w p))] g st ss' rd e) := by
  have hb : .berlin ≤ fork := Nat.le_trans (by decide) hf
  refine Triple.seq (revokeSlotRun hf (by omega) hi hid hs ht).toG ?_
  let k := w (revokedSlot issuer id)
  let cold := decide (k.toBeBytes ∉ ss.accessedStorageKeys.getD message.currentTarget ∅)
  have hc := sloadPrice_le cold
  refine Triple.seq (sload_knownGA (cold := cold) hb
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    rfl (by omega)).toG ?_
  refine Triple.seq (revokePack ht (by omega)).toG ?_
  refine storeThen (cost := 1582) hb
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro st ss' g bound static update logs
  have hw := registryWrite ((ReadsAs.refl state).recordStorageRead _ _) update
  rw [revokeWord_value] at hw
  refine Triple.consequence (revokeEmit (gas := g) static (by omega) ht).toG (fun _ h => h) ?_
  rintro e ⟨after, hl, hk⟩
  exact ⟨st, after, g - 1522, by omega, ⟨hw, by rw [hl, logs]; rfl⟩, hk⟩

/-- Successful termination of either revocation path. -/
def RevokeDone (message : Message fork) (state : TransactionState) (ss : Substate)
    (issuer id : Nat) (e : Evm fork Nat) : Prop :=
  e.running = false ∧ e.error = none ∧ e.output = .empty ∧
    Revokes state e.state ss.logs e.substate.logs message.currentTarget issuer id

private theorem revokeStop {stack : List U256} {st : TransactionState} {sub : Substate}
    (hr : Revokes state st ss.logs sub.logs message.currentTarget issuer id) :
    HoareGA fork (Known CODE message 0x102 stack size [(64, wordBytes (w p))] gas st sub rd)
      (RevokeDone message state ss issuer id) := by
  intro e hk
  obtain ⟨last, reach, stop, -, err, out, -, st, sub⟩ := stopGA
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE]) e hk.1
  exact ⟨last, reach, stop, err, out, by rw [st, sub]; exact hr⟩

/-- Both return addresses from the shared subroutine lead to STOP. -/
theorem revokeFinish (hf : .shapella ≤ fork) (hi : issuer < 2 ^ 160)
    (hid : id < 2 ^ 256) (hs : 96 ≤ size) {tail : List U256}
    (site : tail = [w 0x4da, w id, w 0x101, w REVOKE_SELECTOR] ∨
      ∃ x y z, tail = [w 0x4c9, x, y, z, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR])
    (hg : 3850 + storeGas fork ≤ gas) :
    HoareG fork (Known CODE message 0x655 (w id :: w issuer :: tail)
      size [(64, wordBytes (w p))] gas state ss rd)
      (fun e => (Stuck e ∧ ¬CanStore message state) ∨
        RevokeDone message state ss issuer id e) := by
  have ht : tail.length ≤ 8 := by
    rcases site with rfl | ⟨_, _, _, rfl⟩ <;> simp
  refine Triple.seq (revokeCore hf hi hid hs ht hg) ?_
  rintro e (bad | ⟨st, sub, g, bound, rev, hk⟩)
  · exact ⟨e, .refl _, .inl bad⟩
  suffices run : HoareGA fork (Known CODE message 0x6d6 tail size [(64, wordBytes (w p))]
      g st sub rd) (RevokeDone message state ss issuer id) by
    obtain ⟨last, reach, done⟩ := run.toG e hk
    exact ⟨last, reach, .inr done⟩
  rcases site with rfl | ⟨a, b, c, rfl⟩ <;> ggo [] <;> exact revokeStop rev

end AuthorizationRevocationRegistry
