import AuthorizationRevocationRegistry.Assumptions
import BytecodeLogic.StorageGas

/-!
# The gas that each function needs

Definitions only: gas with which the canonical call of each function runs to its end. Each counts
the dispatcher up to the function's first instruction, between 118 and 185 by the selector's
place in it. The functions that write storage add `storeGas fork` for their one SSTORE
(`bytecode_logic`'s `BytecodeLogic/StorageGas.lean`): 22,100 before Glamsterdam and 110,500 from
it.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork)
open BytecodeLogic

/-- Gas for `currentEpoch`, `status` and `revoked`: 184, the longest way through the dispatcher to
one of them, and 5,000 for the decoder, the reads of storage at the cold price and the return. -/
def VIEW_GAS : Nat := 5184

/-- Gas for `REVOKE_TYPEHASH`: 118 for the dispatcher, 70 for the body and the return, and 6 for
memory up to byte 160. -/
def TYPEHASH_GAS : Nat := 194

/-- Gas for `eip712Domain`: 185 for the dispatcher, 727 for the body with its two copies, and 54
for memory up to byte 672. -/
def DOMAIN_GAS : Nat := 966

/-- Gas for `revoke`: 140 for the dispatcher, 3,970 for the decoder, the read at the cold price,
the log and the return, and the write. -/
def revokeGas (fork : Fork) : Nat := 4110 + storeGas fork

/-- Gas for `advanceEpoch`: 141 for the dispatcher, 9,500 for two reads at the cold price, the
checked increment, the log and the return, and the write. -/
def advanceEpochGas (fork : Fork) : Nat := 9641 + storeGas fork

/-- Gas for `revokeBySig` with the ECDSA signature of an issuer that holds no code: 163 for the
dispatcher; 10,602 for the decoder, the EIP-712 hash, the read of the issuer's code size at the
cold price and the call of ECRECOVER, 3,000 and a cold address; 3,871 for the read at the cold
price, the log and the return; and the write. -/
def revokeBySigGas (fork : Fork) : Nat := 14636 + storeGas fork

end AuthorizationRevocationRegistry
