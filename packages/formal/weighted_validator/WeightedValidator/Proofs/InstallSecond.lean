import WeightedValidator.Proofs.InstallFirst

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

def weightTail (n : Nat) : List U256 :=
  [0,w (228 + 32*n),w (260 + 64*n),0x39c3#256,w (160 + 32*n),0,0,0,128#256] ++ childTail n

-- Validate the second array offset, allocate its space and check its end against the payload.
set_option maxHeartbeats 2700000 in
theorem secondArray (hf : .shapella ≤ fork) (hn : n ≤ 256)
    (off : loadWord message.data 100 32 = w (160 + 32*n))
    (len : loadWord message.data (228 + 32*n) 32 = w n)
    (hs : 96 ≤ size) (bound : size ≤ 131072) (hg : 55000 + cost ≤ gas)
    (space : ∀ f ∈ facts, 96 ≤ f.1 ∧ f.1 + f.2.size ≤ 160 + 32*n)
    (post : ∀ S g, cost ≤ g → size ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0x38e9
        (w (260+32*n) :: w (160+32*n) :: w (192+32*n) :: w (260+64*n) :: weightTail n)
        S ((160+32*n,wordBytes (w n)) :: (64,wordBytes (w (192+64*n))) :: facts)
        g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x3999
      (128#256 :: w (160+32*n) :: w (228+32*n) :: w (228+32*n) :: 0 :: 0 :: 0 :: 0 :: childTail n)
      size ((64,wordBytes (w (160+32*n))) :: facts) gas s ss .empty) Q := by
  unfold childTail
  cfg_to 0x39b0
  rw [off,greaterThan_w (by omega) (by decide),ite_eq_right (by omega)]
  cfg_to 0x38ac
  rw [add_w 68,show 68 + (160+32*n) = 228+32*n by omega,add_w _ 31,
    slt_w (by omega) (by omega),ite_eq_left (by omega)]
  cfg_to 0x387e
  rw [w_toNat (by omega),len]
  refine allocate (p := 160+32*n) (dest := 0x38c3) (cost := 52000 + cost) hf (by simp) hn
    (by omega) (by omega) hs (by omega) (fun f mem => (space f mem).1)
    (by validator_dest) (by decide) ?_
  intro g low
  rw [show 160+32*n+(32+32*n) = 192 + 64*n by omega]
  cfg_to 0x38c7
  refine store (cost := 1000 + cost) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S G ge _ lim budget
  simp only [Nat.reduceAdd]
  ekeep
  rw [keep_all_apart (fun f mem => .inl (space f mem).2)]
  cfg_to 0x38e0
  rw [shl_w 5 (by decide),show 2 ^ 5 = 32 by decide,Nat.mul_comm n 32,
    add_w,add_w,add_w,greaterThan_w (by omega) (by omega),ite_eq_right (by omega)]
  cfg_to 0x38e9
  rw [add_w,show 228 + 32*n + 32 = 260 + 32*n by omega,
    show 160 + (32*n + 32) = 192 + 32*n by omega,
    show 228 + (32*n + (32*n + 32)) = 260 + 64*n by omega]
  exact post S _ (by omega) ge lim

end WeightedValidator.Config.Install
