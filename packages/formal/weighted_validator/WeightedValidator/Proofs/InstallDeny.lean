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

def Closes (Q : Evm fork Nat → Prop) := ∀ e, e.running = false → e.error = some .revert → Q e

theorem closeError {pc : Nat} {x y : U256} (hf : .shapella ≤ fork)
    (hlt : pc < (codeWith imm).size) (hb : (codeWith imm)[pc] = 0xfd)
    (room : x.toNat + y.toNat ≤ size) (bad : Closes Q) :
    HoareG fork (Known (codeWith imm) message pc (x :: y :: tail) size facts gas s ss .empty) Q := by
  refine Triple.consequence (reject (valid := False) (effect := fun _ => False)
    hf hlt hb room (fun h => h)) (fun _ h => h) ?_
  rintro e ⟨stop, h | h⟩
  · exact bad e stop h.2
  exact h.1.elim

theorem errorRoom {size : Nat} (space : p + 32 ≤ size) (bound : size ≤ 131072) :
    (w p).toNat + (sub (add 4#256 (w p)) (w p)).toNat ≤ size := by
  have eq : sub (add 4#256 (w p)) (w p) = 4#256 := by
    rw [sub,add,BitVec.sub_eq_iff_eq_add]
  rw [eq,w_toNat (by omega)]
  change p+4 ≤ size
  omega

macro "throw_at " pc:num " on " bad:term " with " hf:ident "," bound:ident : tactic => `(tactic|
  (cfg_to $pc
   refine store (cost := 200) (by validator_code) (by validator_code)
     $bound (by omega) (by omega) ?_
   intro S G _ room lim budget
   simp only [Nat.reduceAdd]
   ekeep
   cfg_to $pc
   exact closeError $hf (by validator_code) (by validator_code) (errorRoom room lim) $bad))

end WeightedValidator.Config.Install
