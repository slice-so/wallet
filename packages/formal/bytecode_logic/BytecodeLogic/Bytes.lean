import EthLib.Execution.Proofs.Evm.Logic

/-!
# Byte strings and big-endian numbers

Definitions only, for the specifications of the contracts: a number as big-endian bytes
(`beBytes`, `word`), the big-endian number of some bytes of a string (`beAt`), zero bytes (`zeros`)
and a part of a string (`slice`). Byte strings are `ByteArray`s; words are numbers below `2 ^ 256`.
-/

namespace BytecodeLogic

open EthLib.Base (byteAtOrZero)

/-- The number `n` as `k` big-endian bytes (its lowest `8 * k` bits). -/
def beBytes (k n : Nat) : ByteArray := ⟨(EthLib.Base.ByteOrder.toBE k n).toArray⟩

/-- The number `n` as a 32-byte word, as the ABI writes a `uint256` or a `bytes32`. -/
def word (n : Nat) : ByteArray := beBytes 32 n

/-- The big-endian number of the `k` bytes of `b` from `i`, zero past its end. -/
def beAt (b : ByteArray) (i k : Nat) : Nat :=
  EthLib.Base.ByteOrder.ofBE ((List.range k).map fun j => byteAtOrZero b (i + j))

/-- `n` zero bytes. -/
def zeros (n : Nat) : ByteArray := ⟨Array.replicate n 0⟩

/-- The bytes of `b` from `i` to `j`. -/
def slice (b : ByteArray) (i j : Nat) : ByteArray := b.extract i j

end BytecodeLogic
