import WeightedValidator.Proofs.InstallFrames

namespace WeightedValidator.Config.Install

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}
  {i n id amount p size cost : Nat} {tail : List U256}
  {flag key q salt : U256} {facts : List (Nat × ByteArray)} {Q : Evm fork Nat → Prop}

theorem indexSecond (base i : Nat) :
    add 32#256 (add (mul 32#256 (w i)) (w base)) = w (base + (32 + 32 * i)) := by
  rw [show mul 32#256 (w i) = w (32 * i) from (BitVec.ofNat_mul ..).symm,
    add_w, add_w 32, Nat.add_comm (32 * i) base, Nat.add_left_comm]

macro "scratch " loc:num " with " data:ident : tactic => `(tactic|
  (refine Triple.seq (mstore_inGA (start := BitVec.ofNat 256 $loc) (by validator_code) (by validator_code)
     (by change $loc + 32 ≤ _; omega) (by omega)).toG ?_
   simp only [Nat.reduceAdd]
   rw [show (BitVec.ofNat 256 $loc).toNat = $loc by decide]
   try ekeep
   rw [keepLow $data (by decide)]))

-- The two scratch hashes select owners[id][msg.sender] from the decoded array.
set_option maxHeartbeats 2600000 in
theorem existingKey (hf : .shapella ≤ fork) (ht : tail.length ≤ 5)
    (hi : i < n) (hn : n ≤ 256) (data : Arrays n p facts) (elem : Element n i id amount facts)
    (hid : id < 2 ^ 160) (hs : 96 ≤ size) (hg : 2000 + cost ≤ gas)
    (post : ∀ g, cost ≤ g →
      HoareG fork (Known (codeWith imm) message 0x125c
        (ownerSlot message.caller (w id) :: w p :: 32#256 :: 64#256 ::
          0xffffffffffffffffffffffffffffffffffffffff#256 :: 0 :: frame i n flag key salt q tail)
        size ((64,wordBytes (w (p + 96))) :: facts) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x11fe
      (frame i n flag key salt q tail) size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  unfold frame
  cfg_to 0x1206
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x120c
  rw [ltStep hi hn]
  cfg_to 0x1220
  rw [indexSecond 128 i]
  refine Triple.seq (load (by validator_code) (by validator_code) (by omega)
    (List.mem_cons_of_mem _ elem.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x123a
  rw [mask160 hid]
  scratch 0 with data
  cfg_to 0x1241
  scratch 32 with data
  cfg_to 0x124d
  scratch 0 with data
  cfg_to 0x124f
  scratch 32 with data
  cfg_to 0x125a
  scratch 64 with data
  cfg_to 0x125c
  rw [ownerKey,add_w p 96]
  refine keepMem (post _ (by omega)) ?_
  simp
  exact fun _ _ h => .inr (.inr (.inr h))

end WeightedValidator.Config.Install
