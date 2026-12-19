import BytecodeLogic.Erc7913
import EthLib.Execution.Evm.Precompiles.P256Verify
import EthLib.Cryptography.Hash.Sha256

/-!
# What `P256KeyVerifier` accepts

Definitions only, written from the contract's documented format (its NatSpec, ERC-7913, and
WebAuthn level 2 as Solady's `WebAuthn.verify` documents its checks), not from its bytecode:

- `KeyValid`: the key `x(32) ‖ y(32)`, a point of P-256;
- `p256Input`: the 160 bytes `h ‖ r ‖ s ‖ x ‖ y` of a P-256 decision, and `precompileValid`,
  EthLib's P256VERIFY on them;
- `browserAccepts`, `passkeyAccepts`: the two forms of a signature;
- `accepts`: whether the contract accepts, given the P-256 decision `p256`.

SHA-256 is EthLib's `sha256`. Byte strings are `ByteArray`s; words are numbers below `2 ^ 256`.
The byte helpers (`word`, `beAt`, `slice`) are `bytecode_logic`'s `BytecodeLogic/Bytes.lean`; the
call data of `verify` (`verifyCalldata`) and its result (`resultWord`) are its
`BytecodeLogic/Erc7913.lean`. `CodeHash.lean` checks, as it builds, that each byte literal below is
the string or the constant it stands for.
-/

namespace P256KeyVerifier

open EthLib.Base (byteAtOrZero)
open EthLib.Cryptography.Hash (sha256)
open BytecodeLogic

/-! ## P-256 -/

/-- `p`, the modulus of P-256's base field. -/
def P : Nat := EthLib.Cryptography.Secp256r1.Fp.modulus

/-- `n`, the order of P-256's group. -/
def N : Nat := EthLib.Cryptography.Secp256r1.Fn.modulus

/-- The curve's `a`. -/
def A : Nat := P - 3

/-- The curve's `b`. -/
def B : Nat := 0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b

/-- The largest `s` that the contract takes, `⌊n / 2⌋`. -/
def HALF_N : Nat := N / 2

/-- The key is `x(32) ‖ y(32)`. The contract takes only a key of exactly 64 bytes whose
coordinates are both below `p` and on the curve `y² = x³ + a·x + b` modulo `p`. -/
def KeyValid (key : ByteArray) : Prop :=
  key.size = 64 ∧
    let x := beAt key 0 32
    let y := beAt key 32 32
    x < P ∧ y < P ∧ y * y % P = (x * x * x + A * x + B) % P

/-- The 160 bytes of a P-256 decision: the message `h`, the signature `r`, `s` and the key `x`,
`y`, a word each. -/
def p256Input (h r s x y : Nat) : ByteArray :=
  word h ++ word r ++ word s ++ word x ++ word y

/-- EthLib's P256VERIFY decision (EIP-7951) on 160 bytes. -/
def precompileValid (input : ByteArray) : Bool :=
  EthLib.Execution.Evm.Precompiles.P256Verify.isValid input.data.toList

/-! ## The browser form -/

/-- A signature of exactly 64 bytes is a browser key's: `r(32) ‖ s(32)` over the SHA-256 of the
32 bytes of `hash`, with `s ≤ ⌊n / 2⌋`. -/
def browserAccepts (p256 : ByteArray → Bool) (x y hash : Nat) (signature : ByteArray) : Prop :=
  let s := beAt signature 32 32
  s ≤ HALF_N ∧
    p256 (p256Input (beAt (sha256 (word hash)) 0 32) (beAt signature 0 32) s x y) = true

/-! ## The passkey form -/

/-- `{"type":"webauthn.get","challenge":"`, the start of the client data, which the contract
writes. -/
def CLIENT_DATA_PREFIX : ByteArray :=
  ⟨#[0x7b, 0x22, 0x74, 0x79, 0x70, 0x65, 0x22, 0x3a, 0x22, 0x77, 0x65, 0x62, 0x61, 0x75, 0x74,
    0x68, 0x6e, 0x2e, 0x67, 0x65, 0x74, 0x22, 0x2c, 0x22, 0x63, 0x68, 0x61, 0x6c, 0x6c, 0x65,
    0x6e, 0x67, 0x65, 0x22, 0x3a, 0x22]⟩

/-- The base64url alphabet (RFC 4648 §5), `A`–`Z`, `a`–`z`, `0`–`9`, `-`, `_`. -/
def BASE64URL : ByteArray :=
  ⟨#[0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x4f,
    0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x61, 0x62, 0x63, 0x64,
    0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x73,
    0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37,
    0x38, 0x39, 0x2d, 0x5f]⟩

/-- The character of the low 6 bits of `v`. -/
def base64Char (v : Nat) : UInt8 := byteAtOrZero BASE64URL (v % 64)

/-- Base64url without padding (RFC 4648 §5): each 3 bytes give 4 characters, a last 2 bytes 3,
a last byte 2. -/
def base64url (b : ByteArray) : ByteArray := ⟨(go b.data.toList).toArray⟩
where
  go : List UInt8 → List UInt8
    | a :: b :: c :: rest =>
      let v := a.toNat * 2 ^ 16 + b.toNat * 2 ^ 8 + c.toNat
      [base64Char (v / 2 ^ 18), base64Char (v / 2 ^ 12), base64Char (v / 2 ^ 6), base64Char v] ++
        go rest
    | [a, b] =>
      let v := a.toNat * 2 ^ 16 + b.toNat * 2 ^ 8
      [base64Char (v / 2 ^ 18), base64Char (v / 2 ^ 12), base64Char (v / 2 ^ 6)]
    | [a] =>
      let v := a.toNat * 2 ^ 16
      [base64Char (v / 2 ^ 18), base64Char (v / 2 ^ 12)]
    | [] => []

/-- The client data: the prefix, the base64url of the 32 bytes of `hash` (the challenge), then the
signature's tail. -/
def clientData (hash : Nat) (tail : ByteArray) : ByteArray :=
  CLIENT_DATA_PREFIX ++ base64url (word hash) ++ tail

/-- Any other length is a passkey's: `r(32) ‖ s(32) ‖ L(2) ‖ authenticatorData(L) ‖ tail`, with
`L` big-endian, refused below 66 bytes or below `66 + L` bytes. The authenticator data must be
longer than 32 bytes, with the flags User Present and User Verified in its byte 32. The tail must
not be empty and must start with `"`. The signed message is
`SHA-256(authenticatorData ‖ SHA-256(clientData))`, and `s ≤ ⌊n / 2⌋`. -/
def passkeyAccepts (p256 : ByteArray → Bool) (x y hash : Nat) (signature : ByteArray) : Prop :=
  66 ≤ signature.size ∧
    let L := beAt signature 64 2
    let authenticatorData := slice signature 66 (66 + L)
    let tail := slice signature (66 + L) signature.size
    let s := beAt signature 32 32
    66 + L ≤ signature.size ∧
    32 < authenticatorData.size ∧ (byteAtOrZero authenticatorData 32).toNat &&& 0x05 = 0x05 ∧
    0 < tail.size ∧ byteAtOrZero tail 0 = 0x22 ∧
    s ≤ HALF_N ∧
    p256 (p256Input (beAt (sha256 (authenticatorData ++ sha256 (clientData hash tail))) 0 32)
      (beAt signature 0 32) s x y) = true

/-! ## The decision -/

/-- Whether `P256KeyVerifier` accepts `signature` of `hash` by `key`, given the P-256 decision
`p256` on the 160 bytes `h ‖ r ‖ s ‖ x ‖ y`: the key is valid, and the signature is the browser
form when it is 64 bytes, the passkey form otherwise. -/
def accepts (p256 : ByteArray → Bool) (key : ByteArray) (hash : Nat) (signature : ByteArray) :
    Prop :=
  KeyValid key ∧
    if signature.size = 64 then browserAccepts p256 (beAt key 0 32) (beAt key 32 32) hash signature
    else passkeyAccepts p256 (beAt key 0 32) (beAt key 32 32) hash signature

end P256KeyVerifier
