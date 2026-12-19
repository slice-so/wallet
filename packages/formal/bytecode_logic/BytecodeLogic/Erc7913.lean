import BytecodeLogic.Bytes

/-!
# The call of an ERC-7913 verifier

Definitions only, for the specifications of the contracts: the call data of
`verify(bytes,bytes32,bytes)` in the ABI's canonical encoding (`verifyCalldata`) and the word that
it returns (`resultWord`).
-/

namespace BytecodeLogic

/-- The selector of `verify(bytes,bytes32,bytes)`, ERC-7913's magic value. -/
def VERIFY_SELECTOR : Nat := 0x024ad318

/-- The ABI's encoding of a `bytes` argument: its length, then its bytes padded with zeros to a
multiple of 32. -/
def encodeBytes (b : ByteArray) : ByteArray :=
  word b.size ++ b ++ zeros ((32 - b.size % 32) % 32)

/-- The call data of `verify(key, hash, signature)`, in the ABI's canonical encoding: the
selector, the head (the offset of `key`, `hash`, the offset of `signature`), then the tail. -/
def verifyCalldata (key : ByteArray) (hash : Nat) (signature : ByteArray) : ByteArray :=
  beBytes 4 VERIFY_SELECTOR ++ word 0x60 ++ word hash ++ word (0x60 + (encodeBytes key).size) ++
    encodeBytes key ++ encodeBytes signature

/-- The word that `verify` returns: the selector when it accepts, `0xffffffff` otherwise, as a
`bytes4` left-aligned in the word. -/
def resultWord (accepted : Bool) : ByteArray :=
  word ((if accepted then VERIFY_SELECTOR else 0xffffffff) * 2 ^ 224)

end BytecodeLogic
