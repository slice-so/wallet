import BytecodeLogic.Frames

/-!
# SLOAD on known frames

SLOAD of a slot of the account that runs the code, over frames that know a few ranges of memory,
with the gas of a cold or a warm slot: the read is recorded in the state, and the slot joins the
accessed keys.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

variable {fork : Fork} {code : ByteArray} {message : Message fork} {pc size gas : Nat}
  {facts : List (Nat × ByteArray)} {state : State.TransactionState} {substate : Substate}
  {rd : ByteArray} {key : U256} {rest : List U256} {cold : Bool}

/-- The substate after an access of the slot `key` of the account that runs the code. -/
def accessSlot (message : Message fork) (substate : Substate) (key : U256) : Substate :=
  { substate with
    accessedStorageKeys := substate.accessedStorageKeys.insert message.currentTarget
      ((substate.accessedStorageKeys.getD message.currentTarget ∅).insert (U256.toBeBytes key)) }

/-- The price of SLOAD from Berlin is at most that of a cold slot. -/
theorem sloadPrice_le (cold : Bool) : (if cold then 2100 else 100) ≤ 2100 := by
  cases cold <;> decide

/-- From Berlin, SLOAD puts the word of a slot of the account that runs the code in place of its
key, records the read and keeps every fact of memory. -/
theorem sload_knownGA (hf : .berlin ≤ fork) (hlt : pc < code.size) (hbyte : code[pc] = 0x54)
    (hcold : decide (U256.toBeBytes key ∉
      substate.accessedStorageKeys.getD message.currentTarget ∅) = cold)
    (hg : (if cold then 2100 else 100) ≤ gas) :
    HoareGA fork (Known code message pc (key :: rest) size facts gas state substate rd)
      (Known code message (pc + 1)
        (state.getStorage message.currentTarget (U256.toBeBytes key) :: rest) size facts
        (gas - if cold then 2100 else 100)
        (state.recordStorageRead message.currentTarget (U256.toBeBytes key))
        (accessSlot message substate key) rd) :=
  Known.of_atGA fun _ => sloadGA hf hlt hbyte hcold hg

/-- SLOAD over ordinary steps. -/
theorem sload_known (hf : .berlin ≤ fork) (hlt : pc < code.size) (hbyte : code[pc] = 0x54)
    (hcold : decide (U256.toBeBytes key ∉
      substate.accessedStorageKeys.getD message.currentTarget ∅) = cold)
    (hg : (if cold then 2100 else 100) ≤ gas) :
    Hoare fork (Known code message pc (key :: rest) size facts gas state substate rd)
      (Known code message (pc + 1)
        (state.getStorage message.currentTarget (U256.toBeBytes key) :: rest) size facts
        (gas - if cold then 2100 else 100)
        (state.recordStorageRead message.currentTarget (U256.toBeBytes key))
        (accessSlot message substate key) rd) :=
  (sload_knownGA hf hlt hbyte hcold hg).toG.toHoare

/-- An access of a slot keeps the logs. -/
theorem accessSlot_logs : (accessSlot message substate key).logs = substate.logs := rfl

end BytecodeLogic
