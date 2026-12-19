import BytecodeLogic.Messages

/-!
# The gas of a storage write

Definitions only: `storeGas fork`, gas that covers one SSTORE, which a statement about a function
that writes storage names.
-/

namespace BytecodeLogic

open EthLib.Base (Fork)

/-- An upper bound on what SSTORE pays: 22,100 before Glamsterdam, the price of a cold write of a
new word, and five times that from Glamsterdam, where the write also pays state gas. -/
def storeGas (fork : Fork) : Nat := if .glamsterdam ≤ fork then 110500 else 22100

end BytecodeLogic
