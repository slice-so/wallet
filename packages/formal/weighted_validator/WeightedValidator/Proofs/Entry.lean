import WeightedValidator.Proofs.Runtime
import BytecodeLogic.Memory
import BytecodeLogic.Calldata
import BytecodeLogic.Frames

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

macro "validator_code" : tactic => `(tactic| evm_code [runtimeSize, runtimeByte, runtimePush,
  or_true, true_or, CODE, CODE_NAT, CODE_SIZE])

macro "validator_dest" : tactic => `(tactic| evm_dest [runtimeDest, CODE, CODE_NAT, CODE_SIZE])

macro "validator_step" : tactic => `(tactic| evm_stepKGA [runtimeSize, runtimeByte, runtimePush,
  runtimeDest, or_true, true_or, CODE, CODE_NAT, CODE_SIZE])

macro "validator_to" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | (exact Triple.of_imp fun _ h => h) | validator_step |
    (cnorm [$ls,*]; validator_step)))

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate}

-- The dispatcher and the decoder normalize over 150 opcode steps.
set_option maxHeartbeats 3000000 in
theorem decode (hfork : .shapella ≤ fork) (hv : message.value = 0) {gas : Nat}
    {sender hash len pad : Nat}
    (hsel : beAt message.data 0 32 / 26959946667150639794667015087019630673637144422540572481103610249216 = 0xf551e2ee)
    (h4 : beAt message.data 4 32 = sender) (h36 : beAt message.data 36 32 = hash)
    (h68 : beAt message.data 68 32 = 96) (h100 : beAt message.data 100 32 = len)
    (hcds : message.data.size = 132 + pad)
    (ha : sender < 2 ^ 160) (hl : len ≤ pad) (hp : pad < 2 ^ 62)
    (hg : 613 ≤ gas) :
    HoareGA fork (Known (codeWith imm) message 0 [] 0 [] gas state substate .empty)
      (Known (codeWith imm) message 0x21a9 [w len, w 132, w hash, w sender, w 0x435, w 0xf551e2ee]
        96 [(64, wordBytes 128#256)] (gas - 613) state substate .empty) := by
  have mask : sender &&& 1461501637330902918203684832716283019655932542975 = sender := by
    rw [show 1461501637330902918203684832716283019655932542975 = 2 ^ 160 - 1 by rfl,
      Nat.and_two_pow_sub_one_eq_mod, Nat.mod_eq_of_lt ha]
  validator_to [hv, hsel, hcds, h4, h36, h68, h100, mask]

end WeightedValidator
