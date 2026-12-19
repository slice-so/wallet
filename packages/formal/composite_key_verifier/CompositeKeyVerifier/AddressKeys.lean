import CompositeKeyVerifier.Spec

/-!
# Keys of addresses, and the gas that `verify` needs for them

Definitions only: `AddressKey key`, a key whose members are all 20-byte addresses, and
`verifyGas key`, gas with which `verify` runs to its end on such a key.
-/

namespace CompositeKeyVerifier

open EthLib.Base (byteAtOrZero)
open BytecodeLogic

/-- Every member of the key is a 20-byte address: the length of each of its `count` members, which
are then 22 bytes apart from byte 2, is 20. -/
def AddressKey (key : ByteArray) : Prop :=
  ∀ i < (byteAtOrZero key 1).toNat, beAt key (2 + 22 * i) 2 = 20

/-- Gas that suffices for `verify` on a key of addresses: 3000, and 9500 per member.

Before the loop over the members, the dispatcher and the ABI decoder spend 692 gas, and the header
and the digest 805: 1497. A malformed header needs 1000 gas after the decoder. At the end of the
loop, the return needs 400 gas; a member that does not parse needs 1500, and an entry that runs
past the end of the signature 1500 after the 1500 of its member. So 1497 + 1500, rounded up to
3000, covers the code before the loop and every end of it.

Per member, the head of the loop and the member's parse spend at most 1500 gas, the entry's parse
at most 1300, and the check of an address at most 6600, which it also needs, with 3 more for the
growth of memory by the word of refusal (512 to 544 bytes): 9403, rounded up to 9500. A member
passed over spends at most 1500 + 600. -/
def verifyGas (key : ByteArray) : Nat := 3000 + (byteAtOrZero key 1).toNat * 9500

end CompositeKeyVerifier
