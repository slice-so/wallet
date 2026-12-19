import WeightedValidator.Proofs.WalletInput

namespace WeightedValidator

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic BytecodeLogic.Recovery

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size pos : Nat} {facts : List (Nat × ByteArray)} {rd : ByteArray}
  {tail : List U256} {ptr digest account ret : U256}

/-- tryRecoverCalldata reads the returned word or the cleared word at 96 and restores
the free pointer. The approval offsets above scratch memory survive both paths. -/
theorem walletRead (hf : .shapella ≤ fork) (hs : 128 ≤ size)
    (hm : ∀ q ∈ facts, 128 ≤ q.1) (ht : tail.length ≤ 50)
    (flag value : U256) (hr : rd.size = 32 ∨ rd.size = 0 ∧ value = 0) :
    Hoare fork (KnownAny CODE message 0x33e0
      (flag :: ptr :: 0 :: w 65 :: w (133 + pos) :: digest :: 0x31f0#256 :: tail)
      size (if rd.size = 32 then (64, wordBytes value) :: facts else facts) state substate rd)
      (fun e => KnownAny CODE message 0x31f0 (value :: tail)
        size ((64, wordBytes ptr) :: facts) state substate rd e ∨ Failed e) := by
  refine any_of (cost := 150) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have k96 : keep 96 32 facts = facts := keep_all_apart fun q h => .inr (hm q h)
  have k64 : keep 64 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  unfold keep at k96 k64
  parse_until 13284
  refine Triple.seq (mstore_inGA ?_ ?_ (by exact hs) (by omega)) ?_
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hf)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  rcases hr with full | ⟨empty, rfl⟩
  · rw [full, ite_eq_left rfl]
    cnorm [Nat.reduceXor, k96]
    parse_until 13295
    refine Triple.seq (mstore_inGA ?_ ?_ (by change 96 ≤ size; omega) (by omega)) ?_
    · evm_code [CODE, CODE_NAT, CODE_SIZE]
    · evm_code [CODE, CODE_NAT, CODE_SIZE]
    simp only [Nat.reduceAdd, BitVec.reduceToNat]
    parse_until 12784
    rw [k96, k64]
    exact Triple.of_imp fun _ h => ⟨_, h.mono (by simp; exact fun _ _ h => .inr (.inr h))⟩
  · rw [empty, ite_eq_right (by decide : (0 : Nat) ≠ 32)]
    cnorm [Nat.reduceXor, k96]
    parse_until 13295
    refine Triple.seq (mstore_inGA ?_ ?_ (by change 96 ≤ size; omega) (by omega)) ?_
    · evm_code [CODE, CODE_NAT, CODE_SIZE]
    · evm_code [CODE, CODE_NAT, CODE_SIZE]
    simp only [Nat.reduceAdd, BitVec.reduceToNat]
    parse_until 12784
    rw [k96, k64]
    exact Triple.of_imp fun _ h => ⟨_, h.mono (by simp; exact fun _ _ h => .inr (.inr h))⟩

/-- A wallet result skips the key weight guard in _recoverSigner. -/
theorem walletExit (ht : tail.length ≤ 35)
    (hj : isValidJumpDest (validJumpDestinations CODE) ret.toNat = true) (value : U256) :
    Hoare fork (KnownAny CODE message 0x31f0
      (value :: signerStack pos 66 digest (account :: 0 :: ret :: tail))
      size facts state substate rd)
      (fun e => KnownAny CODE message ret.toNat (value :: tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold signerStack
  parse_until 12300
  refine Triple.seq (Known.of_atGA fun _ => jumpGA
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) hj) ?_
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
