import BytecodeLogic.Low

/-!
# Returning a range assembled by copies and stores
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

/-- RETURN over adjacent memory facts, including partial words. -/
theorem return_known_readGA {fork : Fork} {message : Message fork} {code : ByteArray}
    {pc size gas : Nat} {facts : List (Nat × ByteArray)} {state : State.TransactionState}
    {substate : Substate} {returnData : ByteArray} {start length : U256} {out : ByteArray}
    {rest : List U256} (hlt : pc < code.size) (hbyte : code[pc] = 0xf3)
    (hread : readFacts facts start.toNat length.toNat = some out) :
    SpecGA fork (Known code message pc (start :: length :: rest) size facts gas state substate
        returnData)
      (Halted false out gas state substate) := by
  intro evm hk
  exact return_knownGA hlt hbyte List.mem_cons_self (holds_readFacts hk.2.2.2 hread).2
    evm (hk.readFacts hread)

end BytecodeLogic
