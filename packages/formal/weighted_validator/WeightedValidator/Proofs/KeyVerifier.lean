import WeightedValidator.Proofs.KeyGuard
import BytecodeLogic.VerifierCall
import BytecodeLogic.PrecompileCall

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size p v : Nat} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {tail : List U256} {a b c d f g h : U256}

def verifierRest (p v : Nat) (a b c d f g h : U256) (tail : List U256) :=
  w SELECTOR_WORD :: 0 :: w p :: w v :: 0x2287#256 :: a :: b :: c :: d :: f :: g :: h ::
    0x2ff3#256 :: tail

/-- ERC7913.verifies tests the flag, size and selector before _verifiesKey returns. -/
theorem verifierResult (hf : .shapella ≤ fork) (ht : tail.length ≤ 50)
    {flag m : Nat} (hok : flag < 2) (hm : m < 2 ^ 256) :
    Hoare fork (KnownAny CODE message 0x342a (w flag :: verifierRest p v a b c d f g h tail)
      size ((0, wordBytes (w m)) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x2ff3
        (w (if rd.size % 2 ^ 256 = 32 ∧ m = SELECTOR_WORD ∧ flag = 1 then 1 else 0) :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  unfold verifierRest
  parse_until 13362
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  rw [ofNat_eq_w_mod]
  parse_until 12275
  rw [cond_word hm hok (Nat.mod_lt _ (by decide))]
  exact Triple.of_imp fun _ hk => ⟨_, hk.mono fun _ hq => List.mem_cons_of_mem _ hq⟩

/-- From GAS in ERC7913.verifies to _recoverSigner, a true answer implies confirmed
for the verifier and the ABI call data of this key approval. -/
theorem keyVerifier (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets Runs runner)
    {start : State.TransactionState} (reads : ReadsAs state start)
    {signer signature : ByteArray} {dg : Nat} {gas : Nat}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hs : size < 2 ^ 64) (ht : tail.length ≤ 50) (hm : ∀ q ∈ facts, 32 ≤ q.1) :
    let data := verifyCalldata (slice signer 20 signer.size) dg signature
    let to := beAt signer 0 20
    (p + 32, data) ∈ facts → p + 32 + data.size ≤ size →
    (∀ st ss output frame (accepted : Bool), ReadsAs st start →
      (accepted = true → confirmed (verifierAnswers message start) dg (.key signer signature)) →
      KnownAny CODE message 0x2ff3 ((if accepted then 1 else 0) :: tail)
        size facts st ss output frame → Safe bound runner Q frame) →
    Known CODE message 0x3428 (w to :: w (p + 32) :: w data.size :: 0 :: 32#256 ::
      verifierRest p to a b c d f g h tail) size facts gas state substate rd e →
    Safe bound runner Q e := by
  classical
  intro data to mem fit finish entry
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by unfold verifierRest; evm_room) ?_ entry
  intro ask remaining before ready
  refine verifierStaticcall (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hf meets hs fit (by omega) mem rfl hm reads ?_ ready
  rintro after ⟨G, st, ss, output, X, ok, known, width, same, answer⟩
  have flag : (if ok then (1 : U256) else 0) = w (if ok then 1 else 0) := by cases ok <;> rfl
  rw [flag, ← Recovery.wordBytes_beAt width] at known
  refine Safe.of_any (verifierResult hf ht (flag := if ok then 1 else 0)
    (by split <;> decide) (beAt32_lt X 0)) ?_ ⟨G, known⟩
  intro frame result
  by_cases good : output.size % 2 ^ 256 = 32 ∧ beAt X 0 32 = SELECTOR_WORD ∧
      (if ok then 1 else 0) = 1
  · rw [ite_eq_left good] at result
    obtain ⟨length, selector, success⟩ := good
    have yes : ok = true := by cases ok <;> simp at success ⊢
    obtain ⟨answered, first⟩ := answer yes
    have accepts := accepting_of_answered answered length (by
      rw [← first (by have := Nat.mod_le output.size (2 ^ 256); omega),
        ← Recovery.wordBytes_beAt width, selector, resultWord_true_eq_selector])
    exact finish st ss output frame true same (fun _ => decide_eq_true accepts) result
  · rw [ite_eq_right good] at result
    exact finish st ss output frame false same (by simp) result

end WeightedValidator
