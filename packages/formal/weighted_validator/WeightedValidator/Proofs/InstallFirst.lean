import WeightedValidator.Proofs.InstallAllocate
import WeightedValidator.Proofs.InstallDecodeLoop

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

def childTail (n : Nat) : List U256 :=
  [68#256,w (260+64*n),0xea1#256,0,0,0,0,w (192+64*n),68#256,314#256,0x6d61fe70#256]

theorem signedGT {a b : Nat} (ha : a < 2 ^ 255) (hb : b < 2 ^ 255) :
    signedGreaterThan (w a) (w b) = if b < a then 1 else 0 := slt_w hb ha

-- Follow the head offset through the pointer checks to the address array decoder.
set_option maxHeartbeats 2700000 in
theorem firstArray (hf : .shapella ≤ fork) (hn : n ≤ 256)
    (off : loadWord message.data 68 32 = 128#256) (len : loadWord message.data 196 32 = w n)
    (hg : 5000 + cost ≤ gas)
    (post : ∀ g, cost ≤ g →
      HoareG fork (Known (codeWith imm) message 0x3977
        (128#256 :: 160#256 :: w (228 + 32*n) :: 228#256 :: 0 :: 0 :: 0 :: 0 :: childTail n)
        160 [(128,wordBytes (w n)), (64,wordBytes (w (160+32*n)))] g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xe91
      [w (192+64*n),68#256,314#256,0x6d61fe70#256] 96 [(64,wordBytes 128#256)]
      gas s ss .empty) Q := by
  cfg_to 0x3917
  rw [add_w 68,sub_w (by omega) (by omega),slt_w (by omega) (by decide),ite_eq_right (by omega)]
  cfg_to 0x392d
  rw [off,show 68 + (192 + 64*n) = 260 + 64*n by omega]
  cfg_to 0x393d
  rw [signedGT (by omega) (by decide),ite_eq_left (by omega)]
  cfg_to 0x387e
  rw [len]
  refine allocate (p := 128) (dest := 0x394f) (cost := 2500 + cost) hf (by simp) hn
    (by decide) (by decide) (by decide) (by omega) (by simp) (by validator_dest) (by decide) ?_
  intro g low
  rw [show w 128 = 128#256 by rfl,show 128 + (32 + 32*n) = 160 + 32*n by omega]
  cfg_to 0x396c
  rw [shl_w 5 (by decide),show 2 ^ 5 = 32 by decide,Nat.mul_comm n 32,
    add_w,add_w,greaterThan_w (by omega) (by omega),ite_eq_right (by omega)]
  cfg_to 0x3977
  rw [show 196 + (32*n + 32) = 228 + 32*n by omega]
  exact post _ (by omega)

end WeightedValidator.Config.Install
