import BytecodeLogic.PrecompileCall
import WeightedValidator.Proofs.SignerEntry
import BytecodeLogic.Copies

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size off : Nat} {facts : List (Nat × ByteArray)} {rd : ByteArray}
  {tail : List U256}

/-- tryRecoverCalldata saves the free pointer, takes the 65-byte branch and lays
out the digest, v, r and s below the array for the call to ECRECOVER. -/
theorem walletInput (hf : .shapella ≤ fork) (ho : off < 2 ^ 62)
    (hs : 128 ≤ size) (hm : ∀ q ∈ facts, 128 ≤ q.1)
    (ptr digest : U256) (ht : tail.length ≤ 70) :
    Hoare fork (KnownAny CODE message 0x3364 (w 65 :: w off :: digest :: tail)
      size ((64, wordBytes ptr) :: facts) state substate rd)
      (fun e => KnownAny CODE message 0x33de
        (1 :: 0 :: w 128 :: w 64 :: w 32 :: ptr :: 0 :: w 65 :: w off :: digest :: tail)
        size ((0, wordBytes digest) ::
          (64, ⟨(bufferRead message.data off 64).toArray⟩) ::
          (32, wordBytes (w (beAt message.data (off + 64) 1))) :: facts)
        state substate rd e ∨ Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  parse_until 13257
  refine Triple.seq (mstore_inGA ?_ ?_ (by change 64 ≤ size; omega) (by omega)) ?_
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 13263
  refine Triple.seq (calldatacopy_inGA ?_ ?_ (by decide) (by exact hs) (by evm_memGas)) ?_
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  rw [show wordCount 64 = 2 by decide]
  simp only [Nat.reduceMul, Nat.reduceAdd]
  parse_until 13268
  refine Triple.seq (mstore_inGA ?_ ?_ (by change 32 ≤ size; omega) (by omega)) ?_
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  · evm_code [CODE, CODE_NAT, CODE_SIZE]
  simp only [Nat.reduceAdd, BitVec.reduceToNat]
  parse_until 13278
  have keep32 : keep 32 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  have keep64 : keep 64 64 facts = facts := keep_all_apart fun q h => .inr (hm q h)
  have keep0 : keep 0 32 facts = facts :=
    keep_all_apart fun q h => .inr (by have := hm q h; omega)
  cnorm [getByte_zero_w, Nat.add_comm 64 off, beAt_div248]
  unfold keep at keep32 keep64 keep0
  rw [keep32, keep64, keep0]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

open EthLib.Base (toAddressMasked)
open EthLib.Execution.State.TransactionState (ReadsAs)

/-- GAS and STATICCALL in tryRecoverCalldata pass the four words written by
walletInput to ECRECOVER. Failure leaves the input in memory and no return data. -/
theorem walletCall (hf : .shapella ≤ fork) {bound : Nat}
    {runner : MessageRunner fork Nat bound} (meets : Meets RunsPrecompile runner)
    (hp : PrecompileReady message state (toAddressMasked 1)) (hs : 128 ≤ size)
    (ht : tail.length ≤ 80) (digest : U256)
    {Q : Evm fork Nat → Prop} {e : Evm fork Nat} {gas : Nat}
    (ok : let input := word digest.toNat ++ word (beAt message.data (off + 64) 1) ++
          word (beAt message.data off 32) ++ word (beAt message.data (off + 32) 32)
      let out := Precompiles.Ecrecover.compute input
      ∀ g st ss frame, ReadsAs st state →
        Known CODE message 0x33e0 (1 :: tail) size
          (callFacts 64#256 32#256 out facts) g st ss out frame → Safe bound runner Q frame)
    (fail : ∀ g st ss frame, ReadsAs st state →
      Known CODE message 0x33e0 (0 :: tail) size facts g st ss .empty frame →
        Safe bound runner Q frame)
    (h : Known CODE message 0x33de (1 :: 0 :: w 128 :: w 64 :: w 32 :: tail)
      size ((0, wordBytes digest) ::
        (64, ⟨(bufferRead message.data off 64).toArray⟩) ::
        (32, wordBytes (w (beAt message.data (off + 64) 1))) :: facts)
      gas state substate rd e) : Safe bound runner Q e := by
  let input := word digest.toNat ++ word (beAt message.data (off + 64) 1) ++
    word (beAt message.data off 32) ++ word (beAt message.data (off + 32) 32)
  have joined := (h.join (start := 0) (first := wordBytes digest)
    (second := wordBytes (w (beAt message.data (off + 64) 1)))
    (List.mem_cons_self ..) (by simp [size_wordBytes])).join
    (second := ⟨(bufferRead message.data off 64).toArray⟩) (List.mem_cons_self ..)
    (by simp [size_wordBytes])
  have hv := beAt_lt message.data (off + 64) 1
  rw [wordBytes_toNat, wordBytes_w (by omega : beAt message.data (off + 64) 1 < 2 ^ 256),
    word_bufferRead_64, ← ByteArray.append_assoc] at joined
  have ready := joined.mono (fewer := (0, input) :: facts) (by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact List.mem_cons_self ..
    · repeat' first | exact old | apply List.mem_cons_of_mem)
  refine gas_safe (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_room) ?_ ready
  intro G n frame hk
  refine precompileCall_safe (to := 1) (a := 0) (n := w 128) (b := w 64) (k := w 32)
    (price := 3000) (input := input) (output := Precompiles.Ecrecover.compute input)
    meets hf (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) hp
    (by rw [address1_toNat]; exact isPrecompile_one) (by left)
    (by simp [input, size_word, w]) (by exact hs) (by change 96 ≤ size; omega)
    (by rw [address1_toNat]; exact price_one)
    (by intro n h; rw [address1_toNat]; exact run_one_ok h) ?_ ?_ hk
  · intro g st ss after reads _ result
    apply ok g st ss after reads
    apply result.mono
    change ∀ q ∈ callFacts 64#256 32#256 (Precompiles.Ecrecover.compute input) facts,
      q ∈ callFacts 64#256 32#256 (Precompiles.Ecrecover.compute input) ((0, input) :: facts)
    unfold callFacts
    dsimp only
    split
    · exact fun _ hq => List.mem_cons_of_mem _ hq
    · intro q hq
      rcases List.mem_cons.mp hq with rfl | old
      · exact List.mem_cons_self ..
      · obtain ⟨mem, apart⟩ := List.mem_filter.mp old
        exact List.mem_cons_of_mem _ (List.mem_filter.mpr ⟨List.mem_cons_of_mem _ mem, apart⟩)
  · intro g st ss after reads result
    exact fail g st ss after reads (result.mono fun _ hq => List.mem_cons_of_mem _ hq)

end WeightedValidator
