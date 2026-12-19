import CompositeKeyVerifier.Assumptions

/-!
# What completeness assumes of the verifiers that a key names

Definitions only.

- `memberOffset`, `keyMember`: the byte of the key at which a member starts, and the member.
- `VerifierSettles`: a verifier holds code at the state the call of `verify` starts from, and each
  message that the code's STATICCALL sends it with given call data and enough gas ends in a frame,
  which, when it has no error, has used at most that gas, and which answers what `Accepting` says.
- `VerifiersSettle`: each verifier settles on each call data that `verify` can send it for a given
  key, hash and signature.
- `memoryTop`: a bound on the memory that a call of `verify` reaches.
- `verifyGasWith`: gas with which `verify` runs to its end, when each verifier settles with `need`
  gas.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork byteAtOrZero toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-- The byte of the key at which its member of index `i` starts: 2 for the first, and each member
is its 2-byte length and that many bytes. -/
def memberOffset (key : ByteArray) : Nat → Nat
  | 0 => 2
  | i + 1 => memberOffset key i + 2 + beAt key (memberOffset key i) 2

/-- The member of index `i` of the key: the bytes that follow its 2-byte length. -/
def keyMember (key : ByteArray) (i : Nat) : ByteArray :=
  slice key (memberOffset key i + 2) (memberOffset key i + 2 + beAt key (memberOffset key i) 2)

/-- The verifier at `verifier` settles on the call data `data` with `need` gas, for the call `top`
from the state `start`: `start` holds its code, along its route; and each message that the code's
STATICCALL sends it with the call data `data` and `need` gas at least, from a state that reads as
`start` and any substate, ends in a frame; when that frame has no error it has used at most `need`
gas; and it has no error and returns 32 bytes that are the word of acceptance exactly when the
verifier is `Accepting` `data`. -/
def VerifierSettles (top : Message fork) (start : TransactionState) (verifier : Nat)
    (data : ByteArray) (need : Nat) : Prop :=
  (∃ code route,
      start.getCode (start.getAccount (toAddressMasked (BitVec.ofNat 256 verifier))).codeHash =
        .ok code ∧ Routes fork start code route) ∧
  ∀ (msg : Message fork) (state : TransactionState) (substate : Substate),
    VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg →
    ReadsAs state start → need ≤ msg.gas →
    ∃ child : Evm fork Nat, (processMessage fork msg state substate).map Subtype.val = .ok child ∧
      (child.error = none → msg.gas ≤ child.gas + need) ∧
      ((child.error = none ∧ child.output.size % 2 ^ 256 = 32 ∧
          child.output.extract 0 32 = resultWord true) ↔ Accepting top start verifier data)

/-- Each call that `verify(key, hash, signature)` can send to a verifier settles with `need` gas:
for each index `i` below the key's count whose member is longer than 20 bytes, and each byte `a`
of the signature that holds `i` and from which an entry lies in the signature, the verifier in the
member's first 20 bytes settles on the call data of `verify` with the rest of the member, the
digest and the entry's signature: the call data that `signs` asks about. -/
def VerifiersSettle (top : Message fork) (start : TransactionState) (key : ByteArray) (hash : Nat)
    (signature : ByteArray) (need : Nat) : Prop :=
  ∀ i < (byteAtOrZero key 1).toNat, 20 < beAt key (memberOffset key i) 2 →
    ∀ a, (byteAtOrZero signature a).toNat = i →
      a + 3 + beAt signature (a + 1) 2 ≤ signature.size →
      VerifierSettles top start (beAt (keyMember key i) 0 20)
        (verifyCalldata (slice (keyMember key i) 20 (keyMember key i).size)
          (digest top.currentTarget.toU256.toNat hash)
          (slice signature (a + 3) (a + 3 + beAt signature (a + 1) 2))) need

/-- A bound, in bytes, on the memory that a call of `verify` reaches: 546, 240 per member of the
key's `count` (its second byte), and the sizes of the key and of the signature.

The free memory pointer starts at 482 (`0x1e2`), and memory at 512 bytes. Only the check of a
member longer than 20 bytes moves the pointer: by the call data it encodes for the member's
verifier, `196 + padded (L - 20) + padded N` bytes for a member of `L` bytes and an entry of `N`
bytes, which is at most `238 + L + N`. The `L` bytes of members and the `N` bytes of entries lie
in the key and in the signature, so the pointer stays at most
`482 + 240 * count + key.size + signature.size`. Memory ends at most 64 bytes past the pointer:
the encoding writes one word past its call data, and the word that `verify` returns is written at
the pointer. -/
def memoryTop (key signature : ByteArray) : Nat :=
  546 + 240 * (byteAtOrZero key 1).toNat + key.size + signature.size

/-- Gas that suffices for `verify` to run to its end, when each verifier that the key names
settles with `need` gas (`VerifiersSettle`): with `count` the key's second byte and `top` the
price of `memoryTop key signature` bytes of memory,
`3000 + count * (23400 + need) + need / 63 + 1 + 64 * (600 + top) + top`.

- 3000: the dispatcher, the ABI decoder, the header and the digest spend 1497 gas before the loop
  over the members, and a malformed header is refused with 1000 after the decoder.
- `23400 + need` per member: the head of the loop and the member's parse spend at most 1500 gas,
  the entry's parse at most 1300; the check of a member longer than 20 bytes spends at most 13988
  to encode its call data, besides the growth of memory, 2 for GAS, at most 6000 for the access to
  the verifier, at most `need` in the verifier, and 600 to read its answer: 23390 in all, rounded
  up to 23400. The check of a 20-byte member spends at most 6600, and a member passed over 2100.
- `need / 63 + 1`: the STATICCALL forwards all but one 64th of the gas left, so that the verifier
  gets `need` when `need + need / 63 + 1` is left; this part is kept, not spent.
- `64 * (600 + top)`: when the verifier's frame ends with an error, the code goes on with the one
  64th it kept, which must cover 600 gas of steps and the growth of memory by the word of
  refusal, at most `top`; this part is kept, not spent. It also covers the end of the loop and
  each refusal in it, at most 1500 gas and the growth of memory by the returned word.
- `top`: every growth of memory in the run is paid from it, since memory never passes
  `memoryTop key signature` bytes. -/
def verifyGasWith (need : Nat) (key signature : ByteArray) : Nat :=
  3000 + (byteAtOrZero key 1).toNat * (23400 + need) + need / 63 + 1 +
    64 * (600 + memoryGasCost (memoryTop key signature)) +
    memoryGasCost (memoryTop key signature)

end CompositeKeyVerifier
