import BytecodeLogic.Erc7913

/-!
# What `CompositeKeyVerifier` accepts

Definitions only, written from the contract's documented format (its NatSpec and ERC-7913), not
from its bytecode:

- `digest self hash`: the EIP-712 hash that the members sign;
- `parseMembers`, `parseEntries`: the key's members and the signature's entries;
- `accepts`: whether the contract accepts, given what each member's check answers.

Byte strings are `ByteArray`s; words are numbers below `2 ^ 256`. The byte helpers (`beBytes`,
`word`, `beAt`, `zeros`, `slice`) are `bytecode_logic`'s `BytecodeLogic/Bytes.lean`; the call data
of `verify(key, hash, signature)` (`verifyCalldata`) and the word that it returns (`resultWord`)
are its `BytecodeLogic/Erc7913.lean`.
-/

namespace CompositeKeyVerifier

open EthLib.Base (byteAtOrZero)
open EthLib.Execution.Evm (keccak)
open BytecodeLogic

/-! ## The digest -/

/-- `keccak256("EIP712Domain(string name,string version,address verifyingContract)")`. -/
def DOMAIN_TYPEHASH : Nat := 0x91ab3d17e3a50a9d89e63fd30b92be7f5336b03b287bb946787a83a9d62a2766

/-- `keccak256("CompositeKeyVerifier")`. -/
def NAME_HASH : Nat := 0xd382edae2e00f9b2463dab9864ffe4008101e505efa87433e9ba060197db1216

/-- `keccak256("1")`. -/
def VERSION_HASH : Nat := 0xc89efdaa54c0f20c7adf612882df0950f5a951637e0307cdcb4c672f298b8bc6

/-- `keccak256("CompositeKeyApproval(bytes32 hash)")`. -/
def APPROVAL_TYPEHASH : Nat := 0xd22104456dacbdfade9fd1b5d6c981969b7a9dc4115f517d431fefa93fb4a476

/-- The EIP-712 hash that members sign: `CompositeKeyApproval(hash)` under the domain
`CompositeKeyVerifier`, version `1`, verifying contract `self` (the account that runs the code),
with EthLib's Keccak-256. -/
def digest (self hash : Nat) : Nat :=
  (keccak (beBytes 2 0x1901 ++
    word (keccak (word DOMAIN_TYPEHASH ++ word NAME_HASH ++ word VERSION_HASH ++ word self)).toNat ++
    word (keccak (word APPROVAL_TYPEHASH ++ word hash)).toNat)).toNat

/-! ## Members and entries -/

/-- The members of a key, from byte `pos`, `n` of them: each `length(2) ‖ member`. None when the
key ends inside them, or a member is shorter than an address (20 bytes), or is the zero
address. The bytes after the last member are the salt, and are not read. -/
def parseMembers (key : ByteArray) : (n pos : Nat) → Option (List ByteArray)
  | 0, _ => some []
  | n + 1, pos =>
    let length := beAt key pos 2
    if key.size < pos + 2 + length ∨ length < 20 then none
    else if length = 20 ∧ beAt key (pos + 2) 20 = 0 then none
    else (parseMembers key n (pos + 2 + length)).map (slice key (pos + 2) (pos + 2 + length) :: ·)

/-- The entries of a signature, from byte `pos`: each `index(1) ‖ length(2) ‖ signature`, up to
its end. None when an entry runs past the end. -/
def parseEntries (signature : ByteArray) (pos : Nat) : Option (List (Nat × ByteArray)) :=
  if h : signature.size ≤ pos then some []
  else if signature.size < pos + 3 + beAt signature (pos + 1) 2 then none
  else
    let next := pos + 3 + beAt signature (pos + 1) 2
    (parseEntries signature next).map
      (fun rest => ((byteAtOrZero signature pos).toNat, slice signature (pos + 3) next) :: rest)
termination_by signature.size - pos

/-- Each index is below the next one. -/
def Ascending : List Nat → Prop
  | a :: b :: rest => a < b ∧ Ascending (b :: rest)
  | _ => True

/-! ## A member's check -/

/-- The address that Solady's `ECDSA.tryRecoverCalldata` recovers from a 64-byte (EIP-2098) or
65-byte signature of `hash`, by the ECRECOVER precompile as EthLib defines it, as a word: the
precompile's 32-byte output, or 0 when it gives none or the signature has another length. -/
def recovered (hash : Nat) (signature : ByteArray) : Nat :=
  let call (v r s : Nat) : Nat :=
    let out := EthLib.Execution.Evm.Precompiles.Ecrecover.compute
      (word hash ++ word v ++ word r ++ word s)
    if out.size = 32 then beAt out 0 32 else 0
  if signature.size = 64 then
    let vs := beAt signature 32 32
    call (vs / 2 ^ 255 + 27) (beAt signature 0 32) (vs % 2 ^ 255)
  else if signature.size = 65 then
    call (beAt signature 64 1) (beAt signature 0 32) (beAt signature 32 32)
  else 0

/-- Whether a member signed `hash` with `signature`, given what each verifier answers
(`answers verifier data`, `data` being the call data of the call to `verifier`). A 20-byte member
is an address, and signs when ECDSA recovery gives it; a longer member is a verifier's address
and a key, and signs when the verifier accepts `verify(key, hash, signature)`. -/
def signs (answers : Nat → ByteArray → Bool) (member : ByteArray) (hash : Nat)
    (signature : ByteArray) : Bool :=
  if member.size = 20 then recovered hash signature % 2 ^ 160 = beAt member 0 20
  else answers (beAt member 0 20) (verifyCalldata (slice member 20 member.size) hash signature)

/-! ## The decision -/

/-- Whether `CompositeKeyVerifier`, run by the account `self`, accepts `signature` of `hash` by
`key`, given what each verifier answers. A key is `threshold(1) ‖ count(1) ‖ members ‖ salt`; it
accepts when `1 ≤ threshold ≤ count`, the `count` members parse, the signature is exactly
`threshold` entries with ascending indices below `count`, and each entry's member signs the
digest with the entry's signature. -/
def accepts (answers : Nat → ByteArray → Bool) (self : Nat) (key : ByteArray) (hash : Nat)
    (signature : ByteArray) : Prop :=
  2 ≤ key.size ∧
    let threshold := (byteAtOrZero key 0).toNat
    let count := (byteAtOrZero key 1).toNat
    1 ≤ threshold ∧ threshold ≤ count ∧
    ∃ members entries, parseMembers key count 2 = some members ∧
      parseEntries signature 0 = some entries ∧ entries.length = threshold ∧
      Ascending (entries.map (·.1)) ∧
      ∀ entry ∈ entries, ∃ h : entry.1 < members.length,
        signs answers members[entry.1] (digest self hash) entry.2 = true

end CompositeKeyVerifier
