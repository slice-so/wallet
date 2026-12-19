import AuthorizationRevocationRegistry.Proofs.AddressArgument

/-!
# The storage reads and return of `currentEpoch`

The hash inputs are the adjacent words written to scratch memory.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {gas : Nat}

-- Every instruction through RETURN normalizes the memory facts and the stack.
set_option maxHeartbeats 2500000 in
private theorem currentEpochRead (hfork : .shapella ≤ fork)
    (ha : argument message.data 0 < 2 ^ 160)
    (hg : 4800 ≤ gas) :
    HoareGA fork (Known CODE message 0x97
        [w (argument message.data 0),
          w 0xc8, w CURRENT_EPOCH_SELECTOR] 96 [(64, wordBytes 128#256)]
        gas state substate .empty)
      (viewResult state substate
        (word (epochOf state message.currentTarget (argument message.data 0)))) := by
  ggo []
  refine slotReadThen (cost := 200) (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro g200 hg200
  simp only [Nat.reduceAdd]
  ggo []
  refine Triple.consequence (return_knownGA (out := wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    List.mem_cons_self (by rw [size_wordBytes]; rfl))
    (fun _ h => h) ?_
  rintro evm ⟨hr, -, he, ho, -, ht, hu⟩
  refine ⟨hr, he, ?_, ht ▸ (ReadsAs.refl state).recordStorageRead _ _,
    by rw [hu]; rfl⟩
  rw [ho, slotLow64]
  rw [show (1461501637330902918203684832716283019655932542975 : Nat) =
    2 ^ 160 - 1 by decide, Nat.and_comm, Nat.and_two_pow_sub_one_eq_mod, Nat.mod_eq_of_lt ha]
  have h0 : argument message.data 0 < 2 ^ 256 := beAt32_lt _ 4
  simp only [epochOf, epochSlot, slotWord, slotKey,
    wordBytes_toNat, w_toNat h0]
  simp

/-- At the function entry, valid arguments lead to the ABI result of `currentEpoch`. -/
theorem currentEpochBody (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 32 = 1) (ha : argument message.data 0 < 2 ^ 160)
    (hg : 5000 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x89 CURRENT_EPOCH_SELECTOR)
      (viewResult state substate
        (word (epochOf state message.currentTarget (argument message.data 0)))) :=
  Triple.seq (currentEpochDecode hfork hs ha (by omega))
    (currentEpochRead hfork ha (by omega))

end AuthorizationRevocationRegistry
