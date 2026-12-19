import AuthorizationRevocationRegistry.Proofs.AddressArgument

/-!
# The storage reads and return of `status`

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

private theorem joinStatus {x y : U256} {facts : List (Nat × ByteArray)} :
    HoareGA fork (Known CODE message 229 [128#256, 64#256, w STATUS_SELECTOR] 192
      ((160, wordBytes y) :: (128, wordBytes x) :: facts) gas state substate .empty)
      (Known CODE message 229 [128#256, 64#256, w STATUS_SELECTOR] 192
        [(128, wordBytes x ++ wordBytes y)] gas state substate .empty) := by
  refine Triple.seq (Triple.of_imp fun _ h => h.join
    (List.mem_cons_of_mem _ List.mem_cons_self)
    (by rw [size_wordBytes]; exact List.mem_cons_self)) keep_first

-- Every instruction through RETURN normalizes the memory facts and the stack.
set_option maxHeartbeats 2500000 in
private theorem statusRead (hfork : .shapella ≤ fork)
    (ha : argument message.data 0 < 2 ^ 160)
    (hg : 4800 ≤ gas) :
    HoareGA fork (Known CODE message 0x1fd
        [w (argument message.data 1), w (argument message.data 0),
          w 0x24d, w STATUS_SELECTOR] 96 [(64, wordBytes 128#256)]
        gas state substate .empty)
      (viewResult state substate
        (statusOutput state message.currentTarget (argument message.data 0)
          (argument message.data 1))) := by
  ggo []
  refine slotReadThen (cost := 2400) (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro g2400 hg2400
  simp only [Nat.reduceAdd]
  ggo []
  refine slotReadThen (cost := 200) (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro g200 hg200
  simp only [Nat.reduceAdd]
  ggo []
  refine Triple.seq joinStatus ?_
  refine Triple.consequence (return_knownGA (out := wordBytes _ ++ wordBytes _)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    List.mem_cons_self (by rw [ByteArray.size_append, size_wordBytes, size_wordBytes]; rfl))
    (fun _ h => h) ?_
  rintro evm ⟨hr, -, he, ho, -, ht, hu⟩
  refine ⟨hr, he, ?_, ht ▸ ((ReadsAs.refl state).recordStorageRead _ _).recordStorageRead _ _,
    by rw [hu]; rfl⟩
  rw [ho, slotBoolRight, slotLow64]
  rw [show (1461501637330902918203684832716283019655932542975 : Nat) =
    2 ^ 160 - 1 by decide, Nat.and_two_pow_sub_one_eq_mod, Nat.mod_eq_of_lt ha]
  have h0 : argument message.data 0 < 2 ^ 256 := beAt32_lt _ 4
  have h1 : argument message.data 1 < 2 ^ 256 := beAt32_lt _ 36
  simp only [statusOutput, isRevoked, revokedSlot, epochOf, epochSlot, slotWord, slotKey,
    wordBytes_toNat, w_toNat h0, w_toNat h1]
  simp
  rfl

/-- At the function entry, valid arguments lead to the ABI result of `status`. -/
theorem statusBody (hfork : .shapella ≤ fork)
    (hs : viewSizeTest message.data 64 = 1) (ha : argument message.data 0 < 2 ^ 160)
    (hg : 5000 ≤ gas) :
    HoareGA fork (viewStart message state substate gas 0x1ef STATUS_SELECTOR)
      (viewResult state substate
        (statusOutput state message.currentTarget (argument message.data 0)
          (argument message.data 1))) :=
  Triple.seq (statusDecode hfork hs ha (by omega))
    (statusRead hfork ha (by omega))

end AuthorizationRevocationRegistry
