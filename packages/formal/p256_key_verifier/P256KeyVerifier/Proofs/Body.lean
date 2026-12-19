import BytecodeLogic.Modular
import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Proofs.Shapes

/-!
# The calls and branches of the body of `verify`
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

local macro "body_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

variable {state : TransactionState} {substate : Substate} {rd : ByteArray}
  {sL sO h kL kO y x g size : Nat} {facts : List (Nat × ByteArray)}

/-- Initialize the locals and call the key decoder. -/
theorem body_start (hfork : .fusaka ≤ fork) (hg : 29 ≤ g) :
    HoareGA fork (Known CODE message 0x75 (argsStack sL sO h kL kO) size facts g state substate rd)
      (Known CODE message 0x19f
        (w kL :: w kO :: 131#256 :: localsStack 0 0 0 sL sO h kL kO)
        size facts (g - 29) state substate rd) := by
  unfold localsStack argsStack
  body_until 415
  exact Triple.of_imp fun _ h => h

/-- An invalid key skips both checks. -/
theorem body_invalid (hg : 35 ≤ g) :
    HoareGA fork (Known CODE message 0x83
        (w 0 :: w y :: w x :: localsStack 0 0 0 sL sO h kL kO) size facts g state substate rd)
      (Known CODE message 0x143 (localsStack 0 y x sL sO h kL kO)
        size facts (g - 35) state substate rd) := by
  unfold localsStack argsStack
  body_until 323
  exact Triple.of_imp fun _ h => h

/-- A valid key and a 64-byte signature take the browser branch. -/
theorem body_browser (hg : 57 ≤ g) :
    HoareGA fork (Known CODE message 0x83
        (w 1 :: w y :: w x :: localsStack 0 0 0 64 sO h kL kO) size facts g state substate rd)
      (Known CODE message 0xa9 (localsStack 1 y x 64 sO h kL kO)
        size facts (g - 57) state substate rd) := by
  unfold localsStack argsStack
  body_until 169
  exact Triple.of_imp fun _ h => h

/-- All other signature lengths with a valid key call the passkey verifier. -/
theorem body_passkey (hs : sL < 2 ^ 61) (hne : sL ≠ 64) (hg : 86 ≤ g) :
    HoareGA fork (Known CODE message 0x83
        (w 1 :: w y :: w x :: localsStack 0 0 0 sL sO h kL kO) size facts g state substate rd)
      (Known CODE message 0x1d6
        (w y :: w x :: w sL :: w sO :: w h :: 164#256 :: localsStack 1 y x sL sO h kL kO)
        size facts (g - 86) state substate rd) := by
  unfold localsStack argsStack
  body_until 470
  exact Triple.of_imp fun _ h => h

/-- The passkey result joins the browser path. -/
theorem body_join {b : Bool} (hg : 12 ≤ g) :
    HoareGA fork (Known CODE message 0xa4
        (w (boolNat b) :: localsStack 1 y x sL sO h kL kO) size facts g state substate rd)
      (Known CODE message 0x140 (w (boolNat b) :: localsStack 1 y x sL sO h kL kO)
        size facts (g - 12) state substate rd) := by
  unfold localsStack argsStack
  body_until 320
  exact Triple.of_imp fun _ h => h

/-- Replace the key validity flag with the signature result. -/
theorem body_result {b : Bool} (hg : 6 ≤ g) :
    HoareGA fork (Known CODE message 0x140
        (w (boolNat b) :: localsStack 1 y x sL sO h kL kO) size facts g state substate rd)
      (Known CODE message 0x143 (localsStack (boolNat b) y x sL sO h kL kO)
        size facts (g - 6) state substate rd) := by
  unfold localsStack
  body_until 323
  exact Triple.of_imp fun _ h => h

end P256KeyVerifier
