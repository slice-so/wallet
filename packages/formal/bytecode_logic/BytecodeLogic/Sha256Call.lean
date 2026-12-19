import BytecodeLogic.Sha256Precompile
import BytecodeLogic.PrecompileCall
import BytecodeLogic.Peek

/-!
# GAS and STATICCALL to SHA-256

The one-word output is the digest on success. A failure returns no bytes.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Cryptography.Hash (sha256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open GasCosts

variable {fork : Fork} {message : Message fork} {state start : TransactionState}
  {sub : Substate} {code rd input : ByteArray} {pc size g p len off : Nat}
  {rest : List U256} {facts : List (Nat × ByteArray)}

private theorem sha256_answer {out : ByteArray} {ok : Bool}
    (hp : PrecompileReady message start (toAddressMasked 2))
    (ans : WordAnswer message start 2 input out ok) :
    (ok = false ∧ out = .empty) ∨ (ok = true ∧ out = sha256 input) := by
  obtain ⟨msg, st, ss, child, ⟨code, route, hc, hr, hm⟩, reads, ran, hok, ho⟩ := ans
  change st.getCode (st.getAccount (toAddressMasked 2)).codeHash = .ok code at hc
  rw [codeHash_of_readsAs reads hp.2] at hc
  have empty : code = .empty := by
    simp [TransactionState.getCode] at hc
    exact hc.symm
  subst code
  rcases route with _ | ⟨d, c⟩
  case some => exact absurd hr.2.1 (by simp [delegatedAddress, isValidDelegation, DELEGATION_SIZE])
  have pre : precompileAddress fork msg = some 2 := by
    refine precompileAddress_of_precompiles (code := toAddressMasked 2)
      (precompile := toAddressMasked 2) ?_ ?_ (isPrecompile_two)
    · rw [hm]; rfl
    · rw [hm]; exact hp.1
  have ended := processMessage_map_val_precompile (fork := fork) (Meter := Nat)
    (message := msg) (state := st) (substate := ss)
    (meter := GasMeter.start msg.gas msg.reservoir)
    (held := Nat.le_of_eq (LawfulGasMeter.gasHeld_start (Meter := Nat) _ _))
    (.inl ⟨by rw [hm]; simp, rfl, rfl⟩) pre
  rw [ran] at ended
  have enabled : msg.disablePrecompiles = false := by rw [hm]; rfl
  have bytes : msg.data = input := by rw [hm]
  rw [← hok, ← ho, Except.ok.inj ended,
    show GasMeter.start msg.gas msg.reservoir = (msg.gas : Nat) from rfl]
  by_cases enough : 60 + 12 * wordCount input.size ≤ msg.gas
  · rw [precompileEnd_ok (address := 2) enabled (by rw [bytes]; exact run_two_ok enough)]
    exact .inr ⟨rfl, rfl⟩
  · have err : Precompiles.run fork 2 msg.data msg.gas =
        some (.error (.sha256 (.outOfGas (Precompiles.Sha256.gasCost input.size) msg.gas))) := by
      have low : msg.gas < Precompiles.Sha256.gasCost input.size := Nat.lt_of_not_ge enough
      simp [Precompiles.run, isPrecompile_two, Precompiles.Sha256.sha256, bytes, low,
        Except.mapError]
    left
    simp [runPrecompile, enabled, startFrame, GasMeter.gasLeft, err, rollbackOnError,
      exceptionalHalt]

/-- At any gas, a returning SHA-256 call fails or writes the digest. -/
theorem shaCall_safe {bound : Nat} {runner : MessageRunner fork Nat bound}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat} (meets : Meets Runs runner)
    (hf : .shapella ≤ fork) (hlt : pc + 1 < code.size)
    (hgas : code[pc]'(by omega) = 0x5a) (hcall : code[pc + 1] = 0xfa)
    (hp : PrecompileReady message start (toAddressMasked 2)) (reads : ReadsAs state start)
    (hin : (p, input) ∈ facts) (hs : input.size = len) (hi : p + len ≤ size)
    (ho : off + 32 ≤ size) (hz : size < 2 ^ 64) (hr : rest.length ≤ 1018)
    (ok : ∀ gas st ss next, ReadsAs st start →
      Known code message (pc + 2) (1 :: rest) size
        ((off, sha256 input) :: keep off 32 facts) gas st ss (sha256 input) next →
      Safe bound runner Q next)
    (fail : ∀ gas st ss next, ReadsAs st start →
      Known code message (pc + 2) (0 :: rest) size facts gas st ss .empty next →
      Safe bound runner Q next)
    (hk : Known code message pc (2#256 :: w p :: w len :: w off :: 32#256 :: rest)
      size facts g state sub rd e) : Safe bound runner Q e := by
  refine gas_safe (by omega) hgas (by evm_room) ?_ hk
  intro ask gas a ha
  refine wordCall_safe (v := 2) (kept := []) hlt hcall hf meets hz hi ho hin hs
    (by simp) reads ?_ ha
  rintro next ⟨g', st, ss, out, b, hn, r, -, mem, ans⟩
  rcases ans.elim Or.inl (sha256_answer hp) with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  · apply fail g' st ss next r
    refine ⟨hn.1, hn.2.1, hn.2.2.1, ?_⟩
    simpa only [mem, memoryWrite, ByteArray.size_extract, ByteArray.size_empty,
      Nat.min_zero, Nat.sub_zero, ite_true] using ha.2.2.2
  · apply ok g' st ss next r
    refine ⟨hn.1, hn.2.1, hn.2.2.1, ?_⟩
    rw [mem, Nat.min_eq_right (Nat.le_of_eq (sha256_size input)), ByteArray.extract_zero_size]
    have hall := holdsAll_memoryWrite_keep (value := sha256 input) (start := off)
      (by rw [sha256_size, ha.2.1]; exact ho) ha.2.2.2
    rwa [sha256_size] at hall

/-- GAS, a cold access allowance and twice the price to cover the forwarding cap. -/
def shaBudget (len : Nat) := 3002 + 2 * (60 + 12 * wordCount len)

/-- With enough gas the SHA-256 call succeeds and leaves all disjoint facts. -/
theorem shaCall_on (hf : .shapella ≤ fork) (hlt : pc + 1 < code.size)
    (hgas : code[pc]'(by omega) = 0x5a) (hcall : code[pc + 1] = 0xfa)
    (hp : PrecompileReady message state (toAddressMasked 2))
    (hin : (p, input) ∈ facts) (hs : input.size = len) (hi : p + len ≤ size)
    (ho : off + 32 ≤ size) (hz : size < 2 ^ 64) (hr : rest.length ≤ 1018)
    (hd : message.depth + 1 ≤ STACK_DEPTH_LIMIT) (hg : shaBudget len ≤ g)
    (hw : g < 2 ^ 256) :
    HoareOn fork RunsPrecompile ToPrecompile
      (Known code message pc (2#256 :: w p :: w len :: w off :: 32#256 :: rest)
        size facts g state sub rd)
      (fun e => ∃ gas st ss, g - shaBudget len ≤ gas ∧ gas ≤ g ∧ ReadsAs st state ∧
        Known code message (pc + 2) (1 :: rest) size
          ((off, sha256 input) :: facts.filter (Apart off 32)) gas st ss (sha256 input) e) := by
  have hb : Fork.berlin ≤ fork := Nat.le_trans (by decide) hf
  have cb := BytecodeLogic.callBaseCost_le hb
    (decide (toAddressMasked 2#256 ∉ sub.accessedAddresses))
  have wp := w_toNat (n := p) (by omega)
  have wl := w_toNat (n := len) (by omega)
  have wo := w_toNat (n := off) (by omega)
  unfold shaBudget at hg ⊢
  refine HoareOn.seq (HoareOn.of_hoare (Known.of_at fun _ =>
    gas_rule (by omega) hgas (by omega) (by evm_room))) ?_
  refine HoareOn.consequence (precompileCall_on (to := 2#256) (a := w p) (n := w len)
    (b := w off) (k := 32#256) (price := 60 + 12 * wordCount len) (input := input)
    hf hlt hcall hp isPrecompile_two (by rwa [wp]) (by rwa [wl]) (by rwa [wp, wl])
    (by rw [wo]; exact ho) (by rw [← hs]; exact price_two)
    (output := sha256 input) (by rw [← hs]; exact fun _ => run_two_ok)
    hd (by omega) ?_) (fun _ h => h) ?_
  · rw [show (BitVec.ofNat 256 (g - 2)).toNat = g - 2 from w_toNat (by omega),
      subCall_all hb (by omega)]
    unfold maxMessageCallGas
    omega
  · rintro e ⟨st, ss, reads, -, hk⟩
    unfold callFacts at hk
    dsimp only at hk
    rw [wo, show (32#256).toNat = 32 from rfl,
      Nat.min_eq_right (Nat.le_of_eq (sha256_size input)),
      ByteArray.extract_zero_size, sha256_size, ite_eq_right (by decide)] at hk
    exact ⟨_, st, ss, by omega, by omega, reads, hk⟩

end BytecodeLogic
