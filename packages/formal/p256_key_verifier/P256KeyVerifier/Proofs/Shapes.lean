import P256KeyVerifier.Code
import P256KeyVerifier.Spec
import BytecodeLogic.ByteStrings

/-!
# The shapes that the blocks of the code share

Definitions only, for the statements of the blocks of `verify` and their composition: the stacks
at the boundaries of the blocks, the words that `decodePublicKey` reads, the places in memory where
`_verifyPasskey` lays out a passkey's data, the facts of memory at the calls of
`WebAuthnValidation.verify` and of Solady's `WebAuthn.verify`, and the frame that a block leaves
(`After`, `Below`, `PasskeyOk`).
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Cryptography.Hash (sha256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-! ## Stacks -/

/-- A `bool` as the word that the code holds. -/
def boolNat (b : Bool) : Nat := if b then 1 else 0

/-- The arguments of `verify` as the decoder leaves them at its body (`0x75`): the length and the
offset in the call data of `signature`, the hash, the length and the offset of `key`, then the
return address `0x40` and the selector, which the dispatcher keeps. -/
def argsStack (sigLen sigOff hash keyLen keyOff : Nat) : List U256 :=
  [w sigLen, w sigOff, w hash, w keyLen, w keyOff, 64#256, w 38458136]

/-- The stack of the body of `verify` once `decodePublicKey` has returned (from `0x8a`): whether
the signature is valid so far (`v`), the coordinates `y` and `x`, the `bytes4` result (0), then the
arguments. -/
def localsStack (v y x sigLen sigOff hash keyLen keyOff : Nat) : List U256 :=
  w v :: w y :: w x :: 0 :: argsStack sigLen sigOff hash keyLen keyOff

/-! ## The key -/

/-- The `x` that `decodePublicKey` reads: the word at `keyOff` for a key of 64 bytes, else 0. -/
def keyX (data : ByteArray) (keyLen keyOff : Nat) : Nat :=
  if keyLen = 64 then beAt data keyOff 32 else 0

/-- The `y` that `decodePublicKey` reads: the word at `keyOff + 32` for a key of 64 bytes, else
0. -/
def keyY (data : ByteArray) (keyLen keyOff : Nat) : Nat :=
  if keyLen = 64 then beAt data (keyOff + 32) 32 else 0

/-- `isValidPublicKey(x, y)`: both coordinates below `p`, on the curve. -/
def curve (x y : Nat) : Bool :=
  decide (x < P ∧ y < P ∧ y * y % P = (x * x * x + A * x + B) % P)

/-- What `decodePublicKey` returns as `valid`. -/
def keyOk (data : ByteArray) (keyLen keyOff : Nat) : Bool :=
  decide (keyLen = 64) && curve (keyX data keyLen keyOff) (keyY data keyLen keyOff)

/-! ## A passkey's data in memory

For an authenticator data of `L` bytes and a tail of `T` bytes. `_verifyPasskey` allocates the
prefix of the client data (from `0x80`), the hash as `bytes` (from `0xe0`), its base64url (from
`0x120`), then the client data (its length at `0x18c`, its `79 + T` bytes after it), then the
authenticator data; `WebAuthnValidation.verify` allocates two literals (128 bytes), the challenge
(the hash as `bytes`) and the struct `WebAuthnAuth`. -/

/-- The length word of the client data. -/
def CLIENT_DATA_AT : Nat := 0x18c

/-- The length word of the authenticator data. -/
def authAt (T : Nat) : Nat := CLIENT_DATA_AT + 32 + 79 + T

/-- The free memory pointer once the authenticator data is copied. -/
def passkeyFmp (L T : Nat) : Nat := authAt T + 32 + padded L

/-- The challenge, the hash as `bytes`. -/
def challengeAt (L T : Nat) : Nat := passkeyFmp L T + 128

/-- The struct `WebAuthnAuth`. -/
def structAt (L T : Nat) : Nat := challengeAt L T + 64

/-- The free memory pointer at the call of Solady's `WebAuthn.verify`. -/
def soladyFmp (L T : Nat) : Nat := structAt L T + 192

/-- The facts of memory at the call of `WebAuthnValidation.verify` (`0x5e8`): the free memory
pointer, the client data and the authenticator data, each after its length. -/
def passkeyFacts (hash : Nat) (authenticatorData tail : ByteArray) : List (Nat × ByteArray) :=
  [(64, wordBytes (w (passkeyFmp authenticatorData.size tail.size))),
    (CLIENT_DATA_AT, word (79 + tail.size) ++ clientData hash tail),
    (authAt tail.size, word authenticatorData.size ++ authenticatorData)]

/-- The facts of memory at the call of Solady's `WebAuthn.verify` (`0xc0d`): those of
`passkeyFacts` with its free memory pointer, the challenge, and the struct `WebAuthnAuth` (the
authenticator data, the client data, the challenge's index 23, the type's index 1, `r` and
`s`). -/
def soladyFacts (hash r s : Nat) (authenticatorData tail : ByteArray) : List (Nat × ByteArray) :=
  let L := authenticatorData.size
  let T := tail.size
  [(64, wordBytes (w (soladyFmp L T))),
    (CLIENT_DATA_AT, word (79 + T) ++ clientData hash tail),
    (authAt T, word L ++ authenticatorData),
    (challengeAt L T, word 32 ++ word hash),
    (structAt L T, word (authAt T) ++ word CLIENT_DATA_AT ++ word 23 ++ word 1 ++ word r ++
      word s)]

/-! ## Memory at the end of a path -/

/-- The memory that a path leaves for the return of the result word: the free memory pointer `p`,
from `0x80`, with 32 bytes below `top` from it, memory below `top`, and nothing else known. -/
def FreeMemory (top size : Nat) (facts : List (Nat × ByteArray)) : Prop :=
  ∃ p, 0x80 ≤ p ∧ p + 32 ≤ top ∧ size ≤ top ∧ facts = [(64, wordBytes (w p))]

/-- A bound on the memory that a call of `verify` reaches, for a signature of `n` bytes, when the
fallback verifier holds code. -/
def memoryTop (n : Nat) : Nat := 1248 + padded n

/-! ## The frame that a block leaves -/

/-- A frame at `pc` with `stack`, memory of `size` bytes with `facts`, at least `g` gas, and a
state that reads as `start`. -/
def After (message : Message fork) (start : TransactionState) (pc : Nat) (stack : List U256)
    (size : Nat) (facts : List (Nat × ByteArray)) (g : Nat) (evm : Evm fork Nat) : Prop :=
  ∃ g' state substate rd, g ≤ g' ∧ ReadsAs state start ∧
    Known CODE message pc stack size facts g' state substate rd evm

/-- The facts of memory hold the free memory pointer `m`, and every other fact lies in
`[96, m)`. -/
def Below (m : Nat) (facts : List (Nat × ByteArray)) : Prop :=
  (64, wordBytes (w m)) ∈ facts ∧
    ∀ q ∈ facts, q = (64, wordBytes (w m)) ∨ (96 ≤ q.1 ∧ q.1 + q.2.size ≤ m)

/-- What Solady's `WebAuthn.verify` checks of a passkey's data, with `p256` the P-256 decision:
`passkeyAccepts` past its length checks. -/
def PasskeyOk (p256 : ByteArray → Bool) (x y hash r s : Nat) (authenticatorData tail : ByteArray) :
    Prop :=
  32 < authenticatorData.size ∧ (byteAtOrZero authenticatorData 32).toNat &&& 0x05 = 0x05 ∧
    0 < tail.size ∧ byteAtOrZero tail 0 = 0x22 ∧ s ≤ HALF_N ∧
    p256 (p256Input (beAt (sha256 (authenticatorData ++ sha256 (clientData hash tail))) 0 32) r s
      x y) = true

end P256KeyVerifier
