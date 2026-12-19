import WeightedValidator.Proofs.Entry
import WeightedValidator.Spec
import BytecodeLogic.SlotWords
import BytecodeLogic.Reads

namespace WeightedValidator

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

/-- The runtime hashes the name and version returned by _domainNameAndVersion. -/
def runtimeDigest (self hash installHash : Nat) : U256 :=
  keccak (beBytes 2 0x1901 ++
    word (keccak (word DOMAIN_TYPEHASH ++ word (keccak "WeightedValidator".toUTF8).toNat ++
      word (keccak "0.0.1".toUTF8).toNat ++ word self)).toNat ++
    word (keccak (word MESSAGE_TYPEHASH ++ word hash ++ word installHash)).toNat)

private theorem thresholdBits (x : U256) :
    bitwiseAnd 16777215#256 (div x 16777216#256) = w (x.toNat / 2 ^ 24 % 2 ^ 24) := by
  rw [slotMask _ (n := 24) (by decide), div, ite_eq_right (by decide), BitVec.toNat_ofNat,
    Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) x.isLt)]
  rfl

private theorem messageBytes {d n v a i j self : U256} {hash : Nat}
    (hd : d.toNat = DOMAIN_TYPEHASH)
    (hn : memoryReadBytes (wordBytes n) 0 17 = "WeightedValidator".toUTF8)
    (hv : memoryReadBytes (wordBytes v) 0 5 = "0.0.1".toUTF8)
    (ha : a.toNat = MESSAGE_TYPEHASH) (hi : i.toNat = hash) :
    keccak (memoryReadBytes (wordBytes 6401#256) 30 2 ++
      (wordBytes (keccak (wordBytes d ++ (wordBytes (keccak (memoryReadBytes (wordBytes n) 0 17)) ++
        (wordBytes (keccak (memoryReadBytes (wordBytes v) 0 5)) ++ wordBytes self)))) ++
        wordBytes (keccak (wordBytes a ++ (wordBytes i ++ wordBytes j))))) =
      runtimeDigest self.toNat hash j.toNat := by
  rw [hn, hv, show memoryReadBytes (wordBytes 6401#256) 30 2 = beBytes 2 0x1901 by decide]
  simp only [wordBytes_toNat, hd, ha, hi, runtimeDigest, ByteArray.append_assoc]

macro "validator_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; validator_step))

-- The two storage reads and the memory writes for the nested hashes normalize together.
set_option maxHeartbeats 5000000 in
theorem messageBody (hfork : .shapella ≤ fork) {gas len hash sender : Nat}
    (hh : hash < 2 ^ 256) (hg : 7000 ≤ gas) :
    HoareGA fork (Known CODE message 0x21a9
      [w len, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
      96 [(64, wordBytes 128#256)] gas state substate .empty)
      (fun e =>
        let b := runtimeDigest message.currentTarget.toU256.toNat hash
          (installed state message.currentTarget message.caller).installHash
        ∃ s t g, ReadsAs s state ∧ 1000 ≤ g ∧
        Known CODE message 0x29ae
          [w (installed state message.currentTarget message.caller).threshold, w len, w 132,
           b, message.caller.toU256, 0, w 0x223b, b,
           w (installed state message.currentTarget message.caller).threshold,
           0, w len, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
          384 [(64, wordBytes (w 384))] g s t .empty e) := by
  repeat validator_step
  refine slotReadThen (cost := 4500) (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro g h
  simp only [Nat.reduceAdd]
  repeat validator_step
  refine slotReadThen (cost := 2200) (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by omega) ?_
  intro g' h'
  simp only [Nat.reduceAdd]
  validator_until 10670
  refine Triple.of_imp fun e he => ?_
  have hn : memoryReadBytes (wordBytes
      0x576569676874656456616c696461746f72000000000000000000000000000000#256) 0 17 =
      "WeightedValidator".toUTF8 := by decide
  have hv : memoryReadBytes (wordBytes
      0x302e302e31000000000000000000000000000000000000000000000000000000#256) 0 5 =
      "0.0.1".toUTF8 := by decide
  rw [thresholdBits, messageBytes rfl hn hv rfl (w_toNat hh)] at he
  simp only [wordBytes_toNat] at he
  exact ⟨_, _, g' - 737, ((ReadsAs.refl state).recordStorageRead _ _).recordStorageRead _ _, by omega,
    he.mono (by intro fact hf; obtain rfl := List.mem_singleton.mp hf
                exact List.mem_cons_of_mem _ (List.mem_cons_self ..))⟩

end WeightedValidator
