import WeightedValidator.Proofs.KeyVerifier

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size p v : Nat} {facts : List (Nat × ByteArray)}
  {rd : ByteArray} {tail : List U256} {a b c d f g h : U256}

/-- ERC7913.verifies reads the length and passes the bytes following it to STATICCALL. -/
theorem verifierOperands (hf : .shapella ≤ fork) (ht : tail.length ≤ 50)
    (hp : p < 2 ^ 64) {n : Nat} (hn : (p, wordBytes (w n)) ∈ facts) :
    Hoare fork (KnownAny (codeWith imm) message 0x33f8
      (w p :: w v :: 0x2287#256 :: a :: b :: c :: d :: f :: g :: h :: 0x2ff3#256 :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x3428 (w v :: w (p + 32) :: w n :: 0 :: 32#256 ::
        verifierRest p v a b c d f g h tail) size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 100) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro gas hg
  parse_until 13306
  refine Triple.seq (mload_wGA (by omega) (by validator_code)
    (by validator_code) hn (by omega)) ?_
  simp only [Nat.reduceAdd]
  parse_until 13352
  cnorm [Nat.add_comm 32 p]
  exact Triple.of_imp fun _ hk => ⟨_, hk⟩

/-- From the encoded call in _verifiesKey to the return from _recoverSigner,
a nonzero signer can only be the hash of a confirmed key. -/
theorem keyReturnFromVerifier (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets Runs runner)
    {start : State.TransactionState} (reads : ReadsAs state start)
    {signer signature : ByteArray} {digest len off ret : U256}
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hs : size < 2 ^ 64) (ht : tail.length ≤ 35) (hm : ∀ q ∈ facts, 32 ≤ q.1)
    (hj : isValidJumpDest (validJumpDestinations (codeWith imm)) ret.toNat = true) :
    let data := verifyCalldata (slice signer 20 signer.size) digest.toNat signature
    let to := beAt signer 0 20
    let stack := guardStack (keccak signer) len off digest message.caller.toU256 (ret :: tail)
    (p, wordBytes (w data.size)) ∈ facts → (p + 32, data) ∈ facts → p + 32 + data.size ≤ size →
    (∀ st ss output frame value, ReadsAs st start →
      (value = 0 ∨ value = keccak signer ∧
        confirmed (verifierAnswers message start) digest.toNat (.key signer signature)) →
      KnownAny (codeWith imm) message ret.toNat (value :: tail) size facts st ss output frame →
      Safe bound runner Q frame) →
    KnownAny (codeWith imm) message 0x33f8 (w p :: w to :: 0x2287#256 :: a :: b :: c :: d :: f :: g :: h ::
      0x2ff3#256 :: stack) size facts state substate rd e → Safe bound runner Q e := by
  intro data to stack length mem fit finish entry
  have room : stack.length ≤ 50 := by simp [stack, guardStack]; omega
  refine Safe.of_any (verifierOperands hf room (by omega) length) ?_ entry
  rintro before ⟨gas, ready⟩
  refine keyVerifier (signer := signer) (signature := signature) (dg := digest.toNat)
    hf meets reads hs room hm mem fit ?_ ready
  intro st ss output frame accepted same answer result
  refine Safe.of_any (keyExit hf hj ht accepted) ?_ result
  intro after returned
  refine finish st ss output after _ same ?_ returned
  cases accepted
  · exact .inl rfl
  · exact .inr ⟨rfl, answer rfl⟩

end WeightedValidator
