import AuthorizationRevocationRegistry.Proofs.IssuerMismatch

/-! # The precompile call for a matching issuer -/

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

open GasCosts

variable {g issuer id hash off r s v : Nat}

private theorem issuerResult {out input : ByteArray} (ho : out.size = 32) :
    ∀ q ∈ [(546, wordBytes (w (beAt out 0 32))), (64, wordBytes 578#256)],
      q ∈ callFacts 546#256 32#256 out
        [(578, input), (546, wordBytes 0), (64, wordBytes (w 578))] := by
  have hw : wordBytes (w (beAt out 0 32)) = out := by
    rw [← loadWord_eq, wordBytes_loadWord (by omega), memoryReadBytes_of_size ho]
  have hx : out.extract 0 (min 32 out.size) = out := by
    rw [Nat.min_eq_right (Nat.le_of_eq ho), ByteArray.extract_zero_size]
  unfold callFacts
  dsimp only
  rw [show (32#256).toNat = 32 by rfl, hx, hw, ho, ite_eq_right (by decide)]
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact List.mem_cons_self ..
  rw [List.mem_singleton.mp hq]
  exact List.mem_cons_of_mem _ (List.mem_filter.mpr ⟨by right; right; left, by decide⟩)

/-- GAS and STATICCALL spend at most 6002 gas and leave the returned word at 546. -/
theorem issuerCall (hf : .shapella ≤ fork)
    (hp : PrecompileReady message state (toAddressMasked 1))
    (hd : message.depth + 1 ≤ STACK_DEPTH_LIMIT)
    (hn : recovered hash v r s % 2 ^ 160 ≠ 0) (hg : 6100 ≤ g) (hw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (issuerReady message state substate issuer id hash off r s v g)
      (fun e => ∃ (gas : Nat) (st : TransactionState) (ss : Substate) (out : ByteArray),
        g - 6002 ≤ gas ∧ ReadsAs st state ∧
        ss.logs = substate.logs ∧
        Known CODE message 0x5bd (1 :: issuerRest issuer id hash off r s v)
          736 [(546, wordBytes (w (recovered hash v r s))), (64, wordBytes 578#256)]
          gas st ss out e) := by
  let input := word hash ++ word v ++ word r ++ word s
  have ho : (Precompiles.Ecrecover.compute input).size = 32 := by
    apply Classical.byContradiction
    intro bad
    simp [recovered, show (Precompiles.Ecrecover.compute
      (word hash ++ word v ++ word r ++ word s)).size ≠ 32 from bad] at hn
  have hb : Fork.berlin ≤ fork := Nat.le_trans (by decide) hf
  have cb := BytecodeLogic.callBaseCost_le hb
    (decide (toAddressMasked 1 ∉ substate.accessedAddresses))
  unfold issuerReady issuerTail
  refine HoareOn.seq (HoareOn.of_hoare (Known.of_at fun _ =>
    gas_rule (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by omega) (by evm_room))) ?_
  refine HoareOn.consequence (precompileCall_on (to := 1) (a := w 578) (n := w 128)
    (b := w 546) (k := w 32) (price := 3000) (input := input)
    (output := Precompiles.Ecrecover.compute input) hf
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hp (by rw [address1_toNat]; exact isPrecompile_one)
    (by left) (by simp [input, size_word, w]) (by decide) (by decide)
    (by rw [address1_toNat]; exact price_one)
    (by intro n h; rw [address1_toNat]; exact run_one_ok h) hd (by omega) ?_)
    (fun _ h => h) ?_
  · rw [show (BitVec.ofNat 256 (g - 2)).toNat = g - 2 from w_toNat (by omega),
      subCall_all hb (by omega)]
    unfold maxMessageCallGas
    omega
  · rintro e ⟨st, ss, reads, logs, hk⟩
    refine ⟨g - 2 - (callBaseCost fork
      (decide (toAddressMasked 1 ∉ substate.accessedAddresses)) + 3000),
      st, ss, Precompiles.Ecrecover.compute input, ?_, reads, logs, ?_⟩
    · omega
    · unfold recovered
      rw [ite_eq_left ho]
      exact hk.mono (issuerResult ho)

/-- With any gas a successful continuation has the address given by the precompile. -/
theorem issuerCallSafe (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets RunsPrecompile runner)
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat} (hi : issuer < 2 ^ 160)
    (hp : PrecompileReady message state (toAddressMasked 1))
    (post : ∀ (gas : Nat) (st : TransactionState) (ss : Substate) (out : ByteArray) next,
      ReadsAs st state → ss.logs = substate.logs →
      recovered hash v r s % 2 ^ 160 ≠ 0 → recovered hash v r s % 2 ^ 160 = issuer →
      Known CODE message 0x4bf
        [w hash, w 65, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        736 [(64, wordBytes (w 578))] gas st ss out next → Safe bound runner Q next)
    (hk : issuerReady message state substate issuer id hash off r s v g e) :
    Safe bound runner Q e := by
  let input := word hash ++ word v ++ word r ++ word s
  unfold issuerReady issuerTail at hk
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_room) ?_ hk
  intro G n a ha
  refine precompileCall_safe (to := 1) (a := w 578) (n := w 128)
    (b := w 546) (k := w 32) (price := 3000) (input := input)
    (output := Precompiles.Ecrecover.compute input) meets hf
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    hp (by rw [address1_toNat]; exact isPrecompile_one)
    (by left) (by simp [input, size_word, w]) (by decide) (by decide)
    (by rw [address1_toNat]; exact price_one)
    (by intro n h; rw [address1_toNat]; exact run_one_ok h) ?_ ?_ ha
  · intro gas st ss b reads logs hb
    have result : Known CODE message 0x5bd (1 :: issuerRest issuer id hash off r s v)
        736 [(546, wordBytes (w (recovered hash v r s))), (64, wordBytes 578#256)]
        gas st ss (Precompiles.Ecrecover.compute input) b := by
      unfold recovered
      rcases compute_size input with empty | full
      · rw [ite_eq_right (by change ¬(Precompiles.Ecrecover.compute input).size = 32; omega)]
        apply hb.mono
        simp [callFacts, empty, w]
      · rw [ite_eq_left full]
        exact hb.mono (issuerResult full)
    by_cases ok : recovered hash v r s % 2 ^ 160 ≠ 0 ∧ recovered hash v r s % 2 ^ 160 = issuer
    · exact Safe.of_known (extra := 157) result
        (issuerReturn hi ok.2 (ok.2 ▸ ok.1) (by omega))
        (fun _ _ h => post _ _ _ _ _ reads logs ok.1 ok.2 h)
    · exact Safe.of_any (any_of (cost := 300) (R := Failed) (fun _ _ h => h)
        (fun _ hg => issuerMismatch hf hi ok hg)) (fun _ h => Safe.of_failed h) ⟨_, result⟩
  · intro gas st ss b _ hb
    exact issuerFailedCall (issuer := issuer) (id := id) (hash := hash) (off := off)
      (r := r) (s := s) (v := v) hf (hb.mono (by simp))

end AuthorizationRevocationRegistry
