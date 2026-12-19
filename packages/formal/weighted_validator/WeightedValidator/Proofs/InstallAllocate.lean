import WeightedValidator.Proofs.InstallLayout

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

theorem aligned (hn : n ≤ 256) :
    bitwiseAnd 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe0#256
      (w (32 + 32*n + 31)) = w (32 + 32*n) := by
  let mask : U256 := 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe0#256
  let k := 32 + 32*n
  have asOr : k + 31 = k ||| 31 := by
    rw [show k = 2^5 * (n + 1) by unfold k; omega]
    exact Nat.two_pow_add_eq_or_of_lt (by decide) _
  have small : k < 2 ^ 256 := by unfold k; omega
  have low : w k &&& 31#256 = 0#256 := by
    change bitwiseAnd (w k) 31#256 = _
    rw [slotMaskRight _ (n := 5) (by decide),w_toNat small,
      show k % 2^5 = 0 by unfold k; omega]
  have top : w k &&& mask = w k := by
    have whole : mask ||| 31#256 = BitVec.allOnes 256 := by decide
    have eq := BitVec.and_or_distrib_left (x := w k) (y := mask) (z := 31#256)
    rw [whole,BitVec.and_allOnes,low,BitVec.or_zero] at eq
    exact eq.symm
  change bitwiseAnd mask (w (k+31)) = w k
  rw [asOr,← or_w small (by decide),bitwiseAnd,bitwiseOr,BitVec.and_comm,BitVec.and_or_distrib_right,
    top,show w 31 &&& mask = 0#256 by decide,BitVec.or_zero]

-- Both arrays use the same checked allocation helper and have a whole number of words.
set_option maxHeartbeats 2400000 in
theorem allocate {dest : Nat} (hf : .shapella ≤ fork)
    (ht : tail.length ≤ 30) (hn : n ≤ 256) (hp : 128 ≤ p) (top : p ≤ 32768)
    (hs : 96 ≤ size) (hg : 1000 + cost ≤ gas)
    (low : ∀ f ∈ facts, 96 ≤ f.1)
    (jump : isValidJumpDest (validJumpDestinations (codeWith imm)) dest = true)
    (hd : dest < 2 ^ 256)
    (post : ∀ g, cost ≤ g → HoareG fork (Known (codeWith imm) message dest
        (w p :: tail) size ((64,wordBytes (w (p + (32 + 32 * n)))) :: facts) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x387e
      (w n :: 0x38be#256 :: w dest :: tail)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  cfg_to 0x388f
  rw [greaterThan_w (by omega) (by decide),ite_eq_right (by omega)]
  cfg_to 0x386e
  rw [shl_w 5 (by decide),show 2 ^ 5 = 32 by decide,Nat.mul_comm n 32,add_w 32,add_w _ 31,aligned hn,
    add_w,lessThan_w (by omega) (by omega),ite_eq_right (by omega),
    greaterThan_w (by omega) (by decide),ite_eq_right (by omega)]
  cfg_to 0x3879
  refine Triple.seq (mstore_inGA (start := 64#256) (by validator_code) (by validator_code)
    (by change 64+32 ≤ _; omega) (by omega)).toG ?_
  simp only [Nat.reduceAdd,show (64#256).toNat = 64 by decide]
  ekeep
  rw [keep_all_apart (fun f mem => .inr (low f mem))]
  cfg_to 0x387d
  refine Triple.seq (Known.of_atGA fun _ => jumpGA (by validator_code) (by validator_code)
    (by omega) (by rw [w_toNat hd]; exact jump)).toG ?_
  rw [w_toNat hd]
  exact post _ (by omega)

end WeightedValidator.Config.Install
