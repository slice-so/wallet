# Limitations

What the end theorems do not prove, and each hypothesis that restricts them: those of
`composite_key_verifier`, those of `p256_key_verifier`, those of
`authorization_revocation_registry`, `weighted_validator` and `weighted_signatures`, then the
model and the trusted base that they share.

## `composite_key_verifier`

### What `verify_sound` does not say

- It is soundness only. It bounds no gas, and it does not say that a call with a valid signature
  returns the word of acceptance: the code refuses whenever a call to ECRECOVER or to a verifier
  fails, for too little gas or too deep a stack, even for a signature that `accepts` accepts.
  That valid signatures are accepted, with enough gas, is proved by `verify_decides` for calls
  whose verifiers settle on the call data they are sent (`VerifiersSettle`, below), and by
  `verify_decides_addresses` for keys whose members are all addresses.
- It says nothing of a run that ends with an error, such as running out of gas or a revert: not
  its output, and not that it cannot happen.
- Its state is that of `ReadsAs`: the same account, storage and transient storage at every
  address, and the same code at every code hash. The records of what the run read, the original
  words of storage and the record of created accounts may differ. It says nothing of the
  substate (the accessed addresses and storage keys, logs, refunds).
- What a verifier answers is `verifierAnswers`, defined from `Accepting` (below), not from what a
  given verifier's code does. For a key whose members are all 20-byte addresses, `accepts` asks no
  verifier (`accepts_addresses`).

### `Accepting`

`Assumptions.lean` defines what it is for the verifier at an address to accept call data, for the
call of `verify` that starts from a state: some message that the code's STATICCALL would send it
with that call data (`VerifierMessage`: the sender, no value, static, one frame deeper, the
verifier's code or, from Pectra, that of its EIP-7702 delegate), with some gas, from some state
that reads as the start state and some substate, ends with no error and returns an output whose
size, counted as RETURNDATASIZE counts it modulo `2 ^ 256`, is 32, and whose first 32 bytes are
the word of acceptance. It is an existential over the gas and the substate of the verifier's
message: a verifier that accepts with some gas and refuses with other gas is `Accepting`. An
output whose size is 32 more than a nonzero multiple of `2 ^ 256` counts as 32 bytes, as the code
counts it.

### Hypotheses of `verify_sound`

- `hfork`: the fork is Shapella or later, the first with PUSH0, which the bytecode uses.
- `hcode`, `hdata`: the message runs the bytecode with the canonical ABI encoding of
  `verify(key, hash, signature)` (`verifyCalldata`). Other call data is not covered: another
  selector, or an encoding whose offsets or lengths differ, makes the decoder revert or read
  other bytes.
- `hvalue`: the message moves no value. `verify` is not payable, and a call with value reverts;
  that is not proved.
- `hprecompile`: the message's code address is no precompile.
- `hhash`: the hash is a word, as a `bytes32` is.
- `hkey`, `hsig`: the key and the signature are below `2 ^ 61` bytes. Call data that large costs
  far more gas than a block holds.
- `hrecover` (`RecoverReady`): the transaction runs ECRECOVER at address 1 (its map of precompiles
  takes address 1 to itself, as it does unless a simulation moves a precompile), and the account
  at address 1 holds no code.
- `hrun`, `herr`: the theorem is about a run that ends without an error.

It takes no hypothesis on gas, on the depth of the message, or on the verifiers.
`verify_sound_hypotheses` shows that its hypotheses hold together.

### Hypotheses of `verify_decides_addresses`

`hfork`, `hcode`, `hdata`, `hvalue`, `hprecompile`, `hhash`, `hkey`, `hsig` and `hrecover` are
those of `verify_sound`, and:

- `haddresses` (`AddressKey`): each of the key's `count` members has the length 20, so that the
  members are 22 bytes apart from byte 2. A key with a longer member is not covered.
- `hdepth`: the message is at a depth that leaves room for one more frame, the call to ECRECOVER.
  Deeper, the code reads no address and refuses.
- `hgas`: the message has `verifyGas key` gas at least: 3000, and 9500 for each of the key's
  `count` members. The bound is an upper bound on what the code spends, not the exact cost. With
  less gas the theorem says nothing; `verify_sound` still holds.
- `hword`: the gas of the message is below `2 ^ 256`. The code passes its gas to ECRECOVER as a
  word.

It says nothing of the substate, as `verify_sound`. `verify_decides_addresses_hypotheses` shows
that its hypotheses hold together, with a key of one address; no theorem exhibits a signature
that the code accepts for a key of addresses, which would take evaluating ECRECOVER.

### Hypotheses of `verify_decides`

`hfork`, `hcode`, `hdata`, `hvalue`, `hprecompile`, `hhash`, `hkey`, `hsig` and `hrecover` are
those of `verify_sound`, and:

- `hsettle` (`VerifiersSettle message state key hash signature need`): each verifier settles with
  `need` gas on each call data that the call can send it (`VerifierSettles`). Those call data are,
  for each index `i` below the key's count whose member (`keyMember key i`) is longer than 20
  bytes, and each byte `a` of the signature that holds `i` and from which an entry (its index, its
  2-byte length `N` and `N` bytes) lies in the signature (any such byte, not only where the
  signature's entries start), the call data of
  `verify(rest, digest, entry)`, where `rest` is the member after its first 20 bytes, `digest` is
  the EIP-712 digest of `hash` for the account that runs the code, and `entry` is the entry's `N`
  bytes; the verifier is the address in the member's first 20 bytes. For each of them: the
  verifier's code is in the start state, along its route (its own code or, from Pectra, that of
  its EIP-7702 delegate); each message that the code's STATICCALL sends it with that call data and
  `need` gas at least, from any state that reads as the start state and any substate, ends in a
  frame (`processMessage` returns one rather than an error of its own); when that frame has no
  error it has used at most `need` gas; and it has no error and returns 32 bytes that are the word
  of acceptance exactly when the verifier is `Accepting` that call data. So, on those call data,
  its answer depends neither on gas beyond `need`, nor on the substate (whether an address or a
  storage key is warm or cold), nor on the records of what the run read. Nothing is asked of other
  call data, so a verifier whose gas grows with its call data meets it with a `need` that covers
  the call data of this signature. The theorem says nothing for a verifier that does not meet
  this. `verify_decides_hypotheses` shows it of a verifier that holds no code, and
  `verifierSettles_accept` (`Proofs/Example.lean`) of a verifier whose code returns the word of
  acceptance for every call; no theorem proves it of a verifier that checks signatures.
- `hdepth`: the message is at a depth that leaves room for one more frame, the call to ECRECOVER
  or to a verifier. Deeper, the code refuses.
- `hgas`: the message has `verifyGasWith need key signature` gas at least:
  `3000 + count * (23400 + need) + need / 63 + 1 + 64 * (600 + top) + top`, with `count` the
  key's second byte and `top` the price (`memoryGasCost`) of `memoryTop key signature` bytes of
  memory, `546 + 240 * count + key.size + signature.size`, which bounds the memory that the call
  reaches. `need / 63 + 1` and `64 * (600 + top)` are kept at each call to a verifier, not spent:
  the STATICCALL forwards all but one 64th of the gas left, and the code must still refuse with
  the 64th it kept. The bound is an upper bound on what the code needs, not the exact cost. For a
  key of 2 members, 100 bytes, a signature of 12,000 bytes and `need` of 2,000,000 it is
  4,221,477. With less gas the theorem says nothing; `verify_sound` still holds.
- `hword`: the gas of the message is below `2 ^ 256`. The code passes its gas to ECRECOVER and to
  the verifiers as a word.

It says nothing of the substate, as `verify_sound`. `verify_decides_hypotheses` shows that its
hypotheses hold together, with a key whose one member is a verifier at an address that holds no
code and that the transaction maps to no precompile, and a signature with one entry for that
member, so that `hsettle` asks something of that verifier; such a verifier settles on any call
data with any `need` and is never `Accepting`.

`verify_accepts_example` exhibits one call that the code accepts, through `verify_decides`: its
key's one member names a verifier whose code (`ACCEPT_CODE`, `Proofs/Example.lean`) returns the
word of acceptance for every call, so it is `Accepting` every call data and settles with 16 gas.
That verifier checks nothing. No theorem exhibits an accepted signature with ECDSA recovery or
with a verifier that checks a signature. The example's state holds the verifier's code at a fixed
code hash other than that of the empty code, not at the Keccak-256 of the code: showing that the
Keccak-256 of the code is not the hash of the empty code would take evaluating Keccak-256.

### Hypotheses of `verify_refuses_malformed_header`

`hfork`, `hcode`, `hdata`, `hvalue`, `hprecompile`, `hhash`, `hkey` and `hsig` are those of
`verify_sound`, and:

- `hgas`: the message has 1700 gas at least. With less, the theorem says nothing.
- `hbad`: the key's header is malformed.

`verify_refuses_empty_key` shows that the hypotheses on the key and the signature hold.

### Hypotheses of `verify_refuses_empty_signature`

`hfork`, `hcode`, `hvalue`, `hprecompile`, `hhash` and `hkey` are those of `verify_sound`, and:

- `hdata`: the call data is `verifyCalldata key hash ""`, the signature empty.
- `hgas`: the message has 400,000 gas at least, enough for a count of 255 members. With less,
  the theorem says nothing.

It holds for every key below `2 ^ 61` bytes, so its hypotheses hold.

## `p256_key_verifier`

### What `verify_sound` does not say

- It is soundness only. It bounds no gas, and it does not say that a call with a valid signature
  returns the word of acceptance: where `CANARY` holds code, the code takes a failed call of
  P256VERIFY as a refusal, with no error, even for a signature that `accepts` accepts. That valid
  signatures are accepted, with enough gas and room for the calls, is `verify_decides_canary`,
  where `CANARY` holds code. No theorem says it where `CANARY` holds no code.
- It says nothing of a run that ends with an error: not its output, and not that it cannot
  happen. The code reverts when its call of SHA-256 fails in the branch of a 64-byte signature,
  and stops at INVALID when a call of SHA-256 fails in Solady's `WebAuthn.verify` or when the call
  of the fallback verifier fails.
- Its state is that of `ReadsAs`, as `composite_key_verifier`'s, and it says nothing of the
  substate.
- The P-256 decision is `p256Answers`, not what the fallback verifier's code does. Where `CANARY`
  holds no code, the code sends each signature that P256VERIFY does not accept to the fallback
  verifier, and `accepts` then holds with whatever that verifier accepts (`FallbackAccepting`,
  below). No theorem is about the fallback verifier's code. Where `CANARY` holds code, the
  decision is P256VERIFY's alone (`accepts_canary`).

### `accepts`

`Spec.lean` states what the contract documents. For a passkey that is less than WebAuthn asks of
an assertion.

- The key is 64 bytes, `x ‖ y`, each below `p`, on the curve. `accepts` refuses any other key.
- A signature of 64 bytes is `r ‖ s` over the SHA-256 of the 32 bytes of the hash.
- Any other signature is read as `r ‖ s ‖ L ‖ authenticatorData ‖ tail`, with `L` the 2-byte
  length of the authenticator data, and refused when it is shorter than 66 bytes or than
  `66 + L`. `accepts` asks that the authenticator data is longer than 32 bytes and that its byte
  32 has the flags of user presence and of user verification (`0x05`), that the tail is not empty
  and starts with `"`, and that `r`, `s` sign the SHA-256 of the authenticator data followed by
  the SHA-256 of the client data, which is `{"type":"webauthn.get","challenge":"`, the base64url
  of the hash, and the tail. It asks nothing else of the authenticator data (the hash of the
  relying party's identifier, the counter) and nothing of the tail after its first byte (the
  origin, or that the client data is well-formed JSON).
- In both forms `s ≤ ⌊n / 2⌋`, and the P-256 decision is a parameter: `p256Answers` in
  `verify_sound`, EthLib's P256VERIFY (`precompileValid`) in `verify_decides_canary`. No theorem
  relates P256VERIFY to ECDSA over P-256 as mathematics, or EthLib's SHA-256 to the standard.

### `FallbackAccepting`

`Assumptions.lean` defines what it is for the fallback verifier to accept 160 bytes, for the call
of `verify` that starts from a state: some message that the code's STATICCALL would send it with
those bytes as call data (`VerifierMessage`), with some gas, from some state that reads as the
start state and some substate, ends with no error and returns at least 32 bytes whose first 32 are
the word 1. It is an existential over the gas and the substate of that message: a verifier that
accepts with some gas and refuses with other gas is `FallbackAccepting`.

### Hypotheses of `verify_sound`

- `hfork`: the fork is Fusaka or later, the first with P256VERIFY at `0x100`.
- `hcode`, `hdata`, `hvalue`, `hprecompile`, `hhash`: as `composite_key_verifier`'s `verify_sound`
  takes them.
- `hkey`: the key is below `2 ^ 61` bytes.
- `hsig`: the signature is below `2 ^ 31` bytes; the proofs keep the offsets of memory below
  `2 ^ 32`. Call data that large costs far more gas than a block holds.
- `hsha`, `hp256` (`PrecompileReady` at addresses 2 and `0x100`): the transaction runs SHA-256 and
  P256VERIFY at their addresses (its map of precompiles takes each address to itself), and the
  accounts at those addresses hold no code.
- `hzero` (`ZeroReady`): the account at address 0 holds no code, and the transaction maps address
  0 to no precompile. When its first call of SHA-256 fails, Solady's `WebAuthn.verify` sends its
  second call to address 0, and the theorem needs that call to return nothing, so that the code
  stops at INVALID.
- `hfallback`: `FALLBACK_VERIFIER` holds code. After a refusal by Solady's `WebAuthn.verify`, the
  code runs `hasPrecompileOrVerifier`, which asks P256VERIFY a fixed question and reads whether
  `FALLBACK_VERIFIER` holds code: with code there the refusal stands, whatever P256VERIFY
  answers. With no code there, and P256VERIFY not accepting the fixed question, the code checks
  the signature again with a third verifier, at `0xc2b78104907F722DABAc4C69f826a522B2754De4`.
  The theorems do not cover that path.
- `hrun`, `herr`: the theorem is about a run that ends without an error.

It takes no hypothesis on gas, on the depth of the message, or on `CANARY`.
`verify_sound_hypotheses` shows that its hypotheses hold together, for every key, hash and
signature within `hhash`, `hkey` and `hsig`.

### Hypotheses of `verify_decides_canary`

`hfork`, `hcode`, `hdata`, `hvalue`, `hprecompile`, `hhash`, `hkey`, `hsig`, `hsha`, `hp256` and
`hfallback` are those of `verify_sound`, and:

- `hcanary`: `CANARY` holds code, so that the code takes P256VERIFY's answer as final. Without it
  the theorem says nothing: the code then asks the fallback verifier whenever P256VERIFY does not
  accept, and no theorem bounds that verifier's gas or says what it answers. `verify_sound` still
  holds.
- `hdepth`: the message is at a depth that leaves room for one more frame, the calls to SHA-256
  and to P256VERIFY. Deeper, those calls fail.
- `hgas`: the message has `verifyGas signature` gas at least: 18,700 for a signature of 64 bytes;
  for a signature of any other length `n`,
  `42300 + 4 * n + 2 * memoryGasCost (1248 + (n + 31) / 32 * 32)`, which is 43,194 for 156
  bytes. The bound is an upper bound on what the code needs, not the exact cost: it pays for
  `hasPrecompileOrVerifier`, which runs only after a refusal, for cold accesses of the addresses
  that the code calls or reads, and for the gas that each call holds back. With less gas the
  theorem says nothing; `verify_sound` still holds.
- `hword`: the gas of the message is below `2 ^ 256`. The code passes its gas to the precompiles
  as a word.

It says nothing of the substate, as `verify_sound`. `verify_decides_canary_hypotheses` shows that
its hypotheses hold together, for every key, hash and signature within `hhash`, `hkey` and `hsig`.
No theorem exhibits a signature that the code accepts, which would take evaluating SHA-256 and
P256VERIFY. The state of the `_hypotheses` theorems holds one byte of code at `CANARY` and at
`FALLBACK_VERIFIER`, at a fixed code hash other than that of the empty code, not at the Keccak-256
of that byte.

## `authorization_revocation_registry`

### What the theorems do not say

- `called`, the three theorems after it and the `_sound` theorems are soundness only. They bound
  no gas, and they say nothing of a run that ends with an error, such as running out of gas or a
  revert: not its output, and not that it cannot happen, beyond `no_value` and `no_function`.
- They are about one call of the registry's code. That a revocation stays over many calls follows
  call by call from `revocation_stays`; no theorem states it for a sequence, and none states that
  the code of another account cannot write the registry's storage, which is the EVM's.
- Two slots of the registry's mappings are Keccak-256 hashes of their keys. No theorem says that
  different keys have different slots: `revoked_changes`, `revocation_stays` and `epoch_changes`
  name the equality of two slots as an alternative. Where the slots of a revocation and of an
  epoch are equal, `advanceEpoch` can change what `revoked` reads, and a revocation can change
  what `currentEpoch` reads.
- A state that a view leaves is that of `ReadsAs`: the same account, storage and transient
  storage at every address, and the same code at every code hash. A state that a write leaves is
  that of `Writes`: one word of the registry's storage, and otherwise the same account, storage,
  transient storage and code. The records of what the run read, the original words of storage and
  the record of created accounts may differ. Of the substate the theorems state the logs only,
  not the accessed addresses and storage keys or the refunds.
- `revokeBySig_sound` states its arguments as the code decodes them (`argument`,
  `bytesArgument`), for any encoding that the decoder takes, not only the canonical one. It does
  not say that a signature is used once: the registry keeps no nonce, and a signature authorizes
  the same revocation again, which leaves the identifier revoked.
- The signature of an issuer that holds no code is `ecdsaAuthorizes`, through EthLib's ECRECOVER,
  and the hash is `digest`, through EthLib's Keccak-256. No theorem relates ECRECOVER to ECDSA
  over secp256k1 as mathematics, or `digest` to EIP-712 beyond its definition.
- Whether an issuer holds code is what EXTCODESIZE reads when the call runs (`HasCode`): an
  account whose constructor is running reads as one with no code, and from Pectra an account with
  an EIP-7702 delegation reads as one with code, whose `isValidSignature` is its delegate's.

### `ContractAccepting`

`Assumptions.lean` defines what it is for the contract at an issuer's address to accept a
signature, for the call of `revokeBySig` that starts from a state: some message that the code's
STATICCALL would send it with the call data of `isValidSignature(hash, signature)`
(`VerifierMessage`: the registry as sender, no value, static, one frame deeper, the issuer's code
or, from Pectra, that of its EIP-7702 delegate), with some gas, from some state that reads as the
start state and some substate, ends with no error and returns at least 32 bytes whose first 32
are ERC-1271's magic value, left-aligned in a word. It is an existential over the gas and the
substate of that message: a contract that accepts with some gas and refuses with other gas is
`ContractAccepting`. The theorems are about no issuer's code: what a given contract accepts is
that contract's.

### Hypotheses of `called` and of the `_sound` theorems

- `hfork`: the fork is Shapella or later, the first with PUSH0. For `eip712Domain_sound`, `called`,
  `revoked_changes`, `revocation_stays` and `epoch_changes` it is Dencun or later, the first with
  MCOPY, which `eip712Domain` uses.
- `hcode`: the message runs the bytecode.
- `hvalue`: the message moves no value. `called` and the three theorems after it do not take it:
  a call with value ends with an error (`no_value`).
- `hprecompile`: the message's code address is no precompile.
- `hselector`: the call data starts with the function's selector. `called` does not take it: a
  call with data shorter than a selector, or with another selector, ends with an error
  (`no_function`).
- `hdata`, for `revokeBySig_sound`, `called` and the three theorems after it: the call data is
  shorter than `2 ^ 32` bytes, which bounds the memory that the copy of the signature reaches.
  Call data that large costs far more gas than a block holds.
- `hrecover` (`PrecompileReady` at address 1), for the same theorems: the transaction runs
  ECRECOVER at address 1 (its map of precompiles takes address 1 to itself), and the account at
  address 1 holds no code.
- `hrun`, `herr`: the theorems are about a run that ends without an error.
- `hchanged`, `hrevoked`: the premises of `revoked_changes`, `epoch_changes` and
  `revocation_stays`, that a reading differs after the call, or that an identifier is revoked
  before it.

They take no hypothesis on gas, on the depth of the message, on whether the frame may write, on
the account that runs the code, or on the issuer. `sound_hypotheses` shows that the hypotheses of
`called` and of each `_sound` theorem but `revokeBySig_sound` hold together;
`revoked_changes_hypotheses`, `epoch_changes_hypotheses` and `revocation_stays_hypotheses` show it
with the premises. `revokeBySig_hypotheses` shows it for `revokeBySig_sound`, given a signature
that `ecdsaAuthorizes` accepts.

### Hypotheses of the `_runs` theorems

`hfork`, `hcode`, `hvalue` and `hprecompile` are those of the `_sound` theorems, and:

- `hdata`: the call data is the canonical ABI encoding of the function's arguments
  (`revokeCalldata`, `revokeBySigCalldata`, `currentEpochCalldata`, `statusCalldata`,
  `revokedCalldata`, or the selector alone). For other call data the theorems say nothing; the
  `_sound` theorems still hold.
- `hissuer`, `hid`: the issuer is an address and the identifier a word, as an `address` and a
  `bytes32` are.
- `hgas`: the message has the gas of `Gas.lean` at least: 5,184 for `currentEpoch`, `status` and
  `revoked`; 194 for `REVOKE_TYPEHASH`; 966 for `eip712Domain`; `4110 + storeGas fork` for
  `revoke`, `9641 + storeGas fork` for `advanceEpoch` and `14636 + storeGas fork` for
  `revokeBySig`, where `storeGas fork` is 22,100 before Glamsterdam and 110,500 from it. They are
  upper bounds on what the code needs, not exact costs: they pay each read of storage, each
  address and the write at the cold price of a new word. With less gas the theorems say nothing.
- `hstatic`, `haccount`, for the three functions that write: the frame is not static, and the
  state holds the account that runs the code, whose storage EthLib's SSTORE writes. Without them
  the theorems say nothing.
- `hroom`, for `advanceEpoch_runs`: the caller's epoch is below `2 ^ 64 - 1`. At `2 ^ 64 - 1` the
  code panics; `advanceEpoch_sound` states that no call that ends with no error starts there.
- `hrecover`, `hnocode`, `hread`, `hauth`, for `revokeBySig_runs`: the transaction runs ECRECOVER as
  above; the issuer holds no code; the state gives the code at the hash of the issuer's account, a
  lookup that fails in EthLib only for a code hash whose code the state does not hold; and the
  signature is the issuer's (`ecdsaAuthorizes`). No theorem says that `revokeBySig` ends with no
  error for an issuer that holds code: that would take an assumption on the gas and the answer of
  the issuer's contract. `revokeBySig_sound` still holds.
- `hdepth`, `hword`, for `revokeBySig_runs`: the message is at a depth that leaves room for one
  more frame, the call to ECRECOVER, and its gas is below `2 ^ 256`.

`runs_hypotheses` shows that these hypotheses hold together, for every call data and every word
of gas, but for `hauth`: no theorem exhibits a signature that `ecdsaAuthorizes` accepts, which
would take evaluating Keccak-256 and ECRECOVER. `Proofs/Example.lean` checks one as it builds, with
Lean's interpreter: a test, not a theorem. The state of the `_hypotheses` theorems holds the
registry's account with the hash of the empty code, and no code at any address: the message
carries the code that it runs.

## `weighted_validator`

`op_sound` covers both signature formats of `validateUserOp`. Creation is unproved. The entry and message theorems take `codeWith imm`
for arbitrary words. The constructor fills five zero operands of `CODE`. Check the deployed bytes
and constructor values as described in `README.md`.

### Configuration calls

`setThreshold_sound`, `addOwner_sound`, `setWeight_sound`, `removeOwner_sound`,
`onUninstall_sound`, `onInstall_sound` and `onInstall_initialized` assume Shapella or later (`hf`),
`codeWith imm` for any five words (`hc`), canonical outer ABI (`hd`), zero value
(`hv`) and no precompile dispatch (`hp`). The caller and current target can differ.
There is no assumption about the proxy test, substate, deployment or constructor.
Except for `onInstall_initialized`, `can` requires a nonstatic call and a target
account present in the starting state. Each input id fits 160 bits (`hi`), and each
weight or threshold fits 24 bits (`hw`, `hq`). The arbitrary bytes arguments of
`onUninstall_sound` and `onInstall_initialized` are shorter than `2 ^ 61` bytes (`hb`).
Malformed outer encodings and trailing bytes are outside these results.

At any gas an error-free run meets the guard and returns empty bytes with the stated
storage effects. With the following sufficient gas budgets, `Decides` also gives a
run that succeeds if the guard holds and reverts otherwise. These budgets include
cold reads and worst-case writes. They are upper bounds. The theorems say nothing
about precise gas, revert data, logs, refunds or read tracking.

- `setThreshold_sound` uses 380000. `canSetThreshold` requires a nonzero total and
  a threshold in the interval from one through that total.
- `addOwner_sound` uses 400000. `canAdd` checks a live root, a nonzero id distinct
  from the caller, a positive weight, zero existing weight, no removal mark, count
  below 256 and no 24-bit overflow.
- `setWeight_sound` uses 525000. `canSetWeight` checks a live root, positive weights,
  no underflow or overflow and a total still covering the threshold.
- `removeOwner_sound` uses `520000 + 4000 * n`. `canRemove` checks a live owner,
  a nonzero count and a positive remaining total covering the threshold. When it
  holds for a non-head owner, `loc` gives the first predecessor, `n` links from
  the head. A corrupt list with no such predecessor is outside that result.
- `onUninstall_sound` uses `380000 + 130000 * ids.length`. With a nonzero total,
  `path` supplies the finite list from the head to the caller sentinel, with
  pairwise distinct physical owner slots. No list is required for a zero total.
- `onInstall_initialized` requires a nonzero total (`live`). It proves that no
  error-free run exists, and a REVERT from 5000 gas, even for an invalid inner
  payload.
- `onInstall_sound` uses `58610000 + 880000 * xs.length`. The two arrays in `payload`
  have equal lengths of at most 256 (`hn`). For nonempty arrays `sep` separates the
  header from both hash slots and each supplied owner slot from those three slots.
  It permits duplicate owner keys. `Ready` checks the zero starting total, nonempty
  array, nonzero threshold, nonzero ids other than the caller, positive weights,
  zero existing weights, no removal marks, pairwise distinct owner slots, no total
  overflow and a threshold covered by the sum. `fills` gives both payload hash writes,
  the caller sentinel, the ordered list pushes and the final packed header. For an
  empty root, malformed or noncanonical payloads, unequal array lengths and arrays
  longer than 256 are outside the theorem.

The `_hypotheses` witnesses give an assignment on a live header, refusals of the
other three edits on a zero total, a no-op uninstall, installation refused over a
live root and empty arrays refused on an empty root. The successful two-owner
example in `Installation.lean` is an interpreter test. It checks both records, the
header and both hashes without evaluating Keccak-256 in a proof.
The state predicates specify ordered writes to physical keys. `SlotUpdate` preserves
all other storage, account, transient storage and code reads. Neither Keccak
injectivity nor a distinct new hash is assumed. To infer unchanged logical records,
their keys must differ from the written keys. This includes other accounts' records
and previously removed owners off the live list. The header formulas preserve a
positive bounded threshold on well-formed roots with separated slots. The theorems
do not assert that every starting state is reachable or prove a history invariant
through arbitrary calls.

### Signature calls

`message_sound` takes `hash` as given. The EIP-712 domain of
`WeightedMessage(bytes32 hash,bytes32 installHash)` names the validator contract shared by all
accounts and omits the chain id. `isValidSignatureWithSender` reads the caller's `installHash`,
which two accounts can share. The account's ERC-1271 wrapping must bind `hash` to that account
and, unless the message is replayable, to one chain. These proofs do not cover Kernel's nested
typed-data encoding.

- `op_entry` takes `hfork` (Shapella or later), `hcode` (runtime), `hdata` (canonical ABI),
  `hhash` (word) and `hsize` (calldata below `2 ^ 61` bytes). `op_entry_hypotheses` uses Shapella.
- `operationFinal` starts in the decoded frame at `0x19df`. It takes `hf` (Shapella or later),
  `hc` (constructor values at the current target), `hd` (canonical calldata), `hh` (word-sized
  userOpHash). The theorem ends at `0x1a8c`, before the proposal and signature checks.
- `opSender` has no hypotheses. `opCalls` requires canonical calldata shorter than `2 ^ 61`
  bytes. From the corresponding stacks, `proposalSender` and `proposalCalls` take Shapella
  or later and canonical calldata. `proposalCalls` also takes the calldata size bound.
  `proposalCallHash` takes these conditions, at most 40 trailing stack words and a free
  pointer at least 128, within memory and below `2 ^ 64`. `operationCalls` combines the three
  segments with the same pointer and calldata bounds and the stack at `0x1a8c`.
- `proposalLayout` takes the stack at `0x1ae3`, canonical calldata, a pointer from 128 to
  384 and memory at most `2 ^ 62` bytes. `proposalStruct` takes the resulting six words,
  Shapella or later, the same pointer range and memory through the end of those words.
  `proposalReplay` assumes Shapella or later, at most 40 trailing words, pointer 608 and
  memory from 608 to `2 ^ 62` bytes. `proposalChain` takes the same fork, stack and upper
  bound, pointer 480, at least 480 bytes and constructor values. Both chain-bound proofs
  use `cacheChain` at either CHAINID instruction with stack room and at least two gas.
- `operationProposal` starts at `0x1a8c` with the first hash on the stack. It assumes
  Shapella or later, constructor values, canonical calldata shorter than `2 ^ 61` bytes
  and memory from the free pointer (384 replayable, 256 chain-bound) to 416 bytes.
  It ends at `0x1b54` before signature dispatch.
- `opSignature` takes canonical operation calldata shorter than `2 ^ 61` bytes.
  `operationDispatch` takes the same bound, Shapella or later and the frame at `0x1b54`.
  `operationReturn` takes Shapella or later, either verifier’s Boolean return stack and
  a free pointer at byte 64 in `[128, 2 ^ 80)`.
- `opZeroThreshold` and `opParseEntry` take Shapella or later, at most 30 trailing words and
  respectively a zero or nonzero threshold. The zero case requires a valid return destination.
  `opApprovals_of_checked` assumes a positive threshold, a complete parse and `OpChecked`
  from no prior signers, zero previous signer and zero total.
- `opParseToLoop` starts at `0x2e33` on Shapella or later with a matching slice in calldata
  below `2 ^ 61` bytes, a free pointer in `[128, 65536]`, a valid return destination and at most
  22 trailing words. `opApprovalEnds` takes an in-bounds matching signature slice, the same
  fork and calldata bound, a pointer in `[128, 2 ^ 64)` and at most 32 trailing words.
  `approvalLengthAt`, `countLoop` and `fillLoop` require matching in-slice reads, offset and
  length below `2 ^ 61`, and room for their stacks. Counting needs a malformed-item exit.
  Filling needs an `Ends` parse, the count in memory and space for the remaining offsets.
- `opMalformed`, `opEndsHead`, `opEndsCopy` and `opEndsReturn` use the corresponding parser
  frames with at most 32 trailing words. Allocation takes the pointer and count bounds above,
  and copying requires the header in memory and word-sized calldata length. `opNoApprovals`
  needs a zero header, a valid return destination and at most 26 trailing words.
- `opArrayBounds` uses a nonempty `Ends` parse, signature size below `2 ^ 61` and base at most
  65536. `opAllocateSigners` also takes Shapella or later, calldata below `2 ^ 61` bytes, base
  at least 128, the count and retained ranges in the ends array and at most 31 trailing words.
  Its steps `opPriorCount`, `opSignerHead` and `opSignerCopy` take at most 37 trailing words,
  pointers below `2 ^ 64`, prior count below `2 ^ 61` where used and nonoverlapping retained
  ranges. The copy needs the header in memory and word-sized calldata length.
- `opLoopGuard` takes the nonempty count in memory, base below `2 ^ 64`, prior count below
  `2 ^ 61`, index at most the prior count and at most 37 trailing words. `opPriorCall` and
  `opLastCall` take at most 27 trailing words. The latter also needs the header and both bounds.
- `opPriorStep` starts after recovery at `0x2623` on Shapella or later with at most 26 trailing
  words. It takes a signer pointer in `[128, 2 ^ 64)`, a free pointer in `[128, 2 ^ 80)`,
  an allocated array with count
  below `2 ^ 61`, a valid index, total at most the index times `2 ^ 24` and retained memory
  above scratch space and outside the unfilled slots. `opPriorOrder`, `opPriorStore` and
  `opPriorAdvance` allow 37 trailing words. The addition alone assumes a word-sized sum.
  `opPriorRevert` takes the free pointer, either error branch and at most 47 trailing words.
- `opLastStep` starts after recovery at `0x273b` on Shapella or later with at most 26 trailing
  words, at least 128 bytes of memory, facts above scratch space and state reading as the
  initial state. It assumes zero recovery or a matching confirmed signer for the supplied
  approval. `opCheckedLast` takes a matching positive signer and weight, confirmation and a
  valid destination. Both use a complete parse with one more item than the filled array,
  signature length below `2 ^ 61`, base at most 65536, 160-bit entries and their installed
  weight sum on the stack. `opWeightSum` bounds that sum for any list.
- `opLoop` takes the frame at `0x25f7` on Shapella or later, ECRECOVER ready at address 1,
  a valid return destination, a state reading as the initial state, at most 22 trailing words and a `SignatureAt` slice
  shorter than `2 ^ 61` bytes. It needs a complete nonempty parse, its ends at a base in
  `[128, 65536]`, the allocated signer array, its filled 160-bit prefix and the matching index,
  remaining count and installed weight sum. Retained ranges lie between byte 128 and the
  end of the prefix. The free pointer covers the array and lies within memory, at most
  `2 ^ 64 + index * 2 ^ 18` bytes. Its continuation may assume `OpChecked` on success.
- `opVerifyUserOp` takes either call frame at `0x256e` with the installed threshold, caller,
  both digests, empty return data and at most 22 trailing words. It assumes Shapella or later,
  ECRECOVER ready, state reading as the initial state, a matching signature slice in calldata below
  `2 ^ 61` bytes, a free pointer in `[128, 65536]` and memory at most `2 ^ 62` bytes. The
  continuation at a valid return destination may assume preserved reads, a pointer in `[128, 2 ^ 80)` and
  `opApprovals` on success.
- `opMerkleHeader` takes the frame at `0x2ccb` on Shapella or later, signature length and
  proof offset below `2 ^ 61`, a valid return destination and at most 30 trailing words.
- `opMerkleFields` takes the full header, `SignatureAt`, Shapella or later, signature length
  below `2 ^ 61` and at most 30 trailing words. `opMerkleNext` uses that length and stack
  bound, room for the header and a count below 256. `opMerkleGuard` takes the resulting
  end below `2 ^ 62`, the header bounds and a valid return destination on Shapella or later.
- `opMerkleRead` takes Shapella or later, at most 30 trailing words, signature offset and length
  below `2 ^ 61` and a full sibling before the in-bounds end. `opMerkleAdvance` needs the cursor
  below `2 ^ 61`. `opMerkleExit` needs the cursor at the end below `2 ^ 61` and a valid return
  destination. Both take the same stack bound.
- `opMerklePair` takes the sibling and node at `0x2dad`, at most 40 trailing words, a free
  pointer in `[128, 2 ^ 61)` and memory at most `2 ^ 62` bytes.
- `opMerkleFold` takes the initial loop frame at `0x2d7d` on Shapella or later, at most
  30 trailing words, `SignatureAt`, a signature shorter than `2 ^ 61` bytes and a prefix
  fitting before the proof end within the signature. The free pointer starts at least at
  128 within memory, stays below `2 ^ 61` after the prefix and memory is at most `2 ^ 62`.
- `opMerkleRoot` takes the `opMerkleHeader` conditions, `SignatureAt`, memory at most
  `2 ^ 62` bytes and a free pointer in `[128, 2 ^ 60)` within memory. The count byte bounds
  allocation for the whole proof. Only a true result implies `merkleProof`.
- `opBatchStart`, `opBatchFirst` and `opBatchSecond` use the entry and two Boolean return
  frames on Shapella or later with at most 15 trailing words.
- `opBatchRoots` takes the batch frame at `0x247f` on Shapella or later, at most 15 trailing
  words, `SignatureAt`, a signature shorter than `2 ^ 61` bytes, memory at most `2 ^ 62`
  bytes and a free pointer in `[128, 736]` within memory.
- `opBatchEncode` assumes Shapella or later, either encoding frame with at most 30 trailing
  words, a pointer in `[128, 2 ^ 60)` and memory at most `2 ^ 62` bytes. `opBatchStruct`
  takes the two words in memory after the length slot, the same pointer range and at most
  40 trailing words. `opBatchReplay` takes the struct hash on Shapella or later with at most
  38 trailing words, a valid return destination, the same pointer range within memory and
  memory at most `2 ^ 62` bytes.
- `opBatchHashes` takes the roots at `0x24cc` on Shapella or later with at most 28 trailing
  words, a pointer in `[128, 50000]` and memory at most `2 ^ 62` bytes. `opBatchSlice` takes
  both digests at `0x254c`, Shapella or later, at most 15 trailing words, signature
  length below `2 ^ 61` and a cursor within the signature. `opBatchReturn` needs only
  the return frame at `0x255e`.
- `opBatchSuffix` takes a matching in-bounds slice and an offset within it.
- `opVerifyOperations` takes the batch frame with the installed threshold, empty return data
  and at most 11 trailing words. It assumes Shapella or later, ECRECOVER ready, state reading
  as the initial state, a matching in-bounds signature slice in calldata below `2 ^ 61` bytes,
  memory at most `2 ^ 62` bytes and a pointer in `[128, 736]` within memory. Its continuation
  may assume preserved reads, a pointer in `[128, 2 ^ 80)` and `batchApprovals` on success.
- `opLastId`, `opLastWeight` and `opPriorWeight` use the operation stack,
  Shapella or later and at most 26 trailing words. The last-signer exits need a valid return destination.
  Both weight reads and their slot calculations
  (`opLastSlot`, `opPriorSlot`) need at least 128 memory bytes and retained facts starting at
  byte 64 or later. The slot calculations allow 32 trailing words.
- `opDuplicateScan` assumes an array pointer below `2 ^ 64`, a count below `2 ^ 61`, the count
  and remaining 160-bit identifiers in memory, a matching cursor and at most 37 trailing words.
  `opCountLast` takes a Boolean duplicate flag, at most 37 trailing words and a sum that fits a
  word. `opThreshold` takes a word-sized total and threshold and a valid return destination.
  `opFinish` combines these from `0x27c1` on Shapella or later with the full array, the same
  pointer, count, sum, threshold and destination conditions and at most 26 trailing words.
- `operationStorage` assumes Shapella or later and at least 7000 gas plus any requested reserve. `operationFinal` removes
  the gas bound. `opNonce`, `opMode` and `cacheWords` need no hypotheses. `operationDomain` takes
  constructor values. `replayHash` and `chainHash` take the first hash frame, Shapella or later
  and at most 40 trailing stack words. `chainHash` also takes constructor values.
- `op_sound` takes the entry conditions on Dencun or later, `hconstructor` (constructor values),
  `hvalue` (zero value), `hprecompile` (the call runs the code), `hrecover` (ECRECOVER ready
  at address 1), `hrun` (an actual `processMessage` result) and `herr` (no error).
  It takes userOpHash as given. Validation reverts,
  including for invalid non-final approvals, are EntryPoint refusals outside `herr`.
- `exampleOpRunAt` takes Shapella or later, the runtime, canonical `exampleOp` calldata
  with hash zero, zero value, no precompile dispatch, a zero installed threshold and
  at least 15000 gas. `exampleOpRun` specializes it to Dencun. `op_sound_hypotheses`
  supplies these and the remaining conditions on an empty state.
- `message_sound` assumes `hfork` (Dencun or later), the code, data, value and bounds of
  `message_entry` below, `hprecompile` (the call runs the code), `hrecover` (ECRECOVER ready
  at address 1), `hrun` (an actual `processMessage` result) and `herr` (no error). It uses
  initial `verifierAnswers`. Child calls can fail. `message_sound_hypotheses` gives a Dencun refusal.
- `message_refusal` takes the entry hypotheses, `hprecompile`, `hrun`, `herr` and `hzero`
  (zero threshold or empty signature). `message_refusal_hypotheses` gives both on Dencun
  with 10,000 gas and ECRECOVER ready.
- `bodyAny` takes the decoded frame, Shapella or later and a word-sized hash.
  `runtimeDigest_eq` holds for all inputs. `enterParseAny` requires a nonzero threshold.
- `approvalEnds` takes the frame from `enterParseAny`, `hf` (Shapella or later), `hd`
  (canonical calldata), `hl` (signature size below `2 ^ 61`) and `hne` (nonempty signature).
- `SignatureAt` requires an offset below `2 ^ 61`, a slice fitting in calldata and matching
  reads throughout it. `messageSignatureAt` derives it from canonical message calldata.
  `signatureAtSlice` takes an in-bounds matching slice and calldata below `2 ^ 61` bytes.
  `approvalStart` and `approvalEnd` require Shapella or later, an array base below `2 ^ 64`,
  a valid index, count below `2 ^ 61`, the corresponding array words and at most 50 trailing
  words. The end check takes ordered offsets within the signature of length below `2 ^ 61`.
- `signerEntry` assumes `hf`, `SignatureAt`, `hl`, one successful `nextApproval` and at most
  50 words below the approval and digest at `_recoverSigner`.
- `approvalCall` takes loop locals at `0x29e4`, index below count, count below `2 ^ 61` and
  at most 30 words below the locals. `approvalSignerEntry` takes `hf`, `hd`, `hl`, an `Ends`
  parse from zero, a valid index, the array in memory and at most 49 words below the digest.
- `walletInput` starts with length 65 on the stack, an offset below `2 ^ 62`, at least 128
  bytes of memory, the free pointer at 64, other facts at or above 128 and at most 70
  words below the digest. `walletCall` takes the resulting input layout, at most 80 words
  below the call arguments, `PrecompileReady` at address 1 and a runner meeting
  `RunsPrecompile`. Both require Shapella or later.
- `walletSigner` takes the same fork, runner and precompile conditions, `SignatureAt`,
  a signature shorter than `2 ^ 61` bytes and a parsed wallet approval. It assumes at least
  128 bytes of memory, the free pointer at 64, retained ranges starting at 128 or later,
  a valid jump destination and at most 37 words below the return address. At arbitrary
  gas or depth the call can fail even for a valid signature, giving zero.
- `keySignerSlice` takes Shapella or later, `SignatureAt`, the same signature bound,
  an in-bounds approval containing its two-byte length and signer, and at most 50 words
  below the digest.
- `keyGuard` takes the same fork, calldata and size bound, a parsed key approval, a free
  pointer from 128 through the current memory size and below `2 ^ 80`, retained ranges
  between 128 and that pointer, a valid return destination and at most 37 words below it.
  `keyExit` assumes that destination, stack bound and fork, and the Boolean verifier result.
- `verifierSlice` takes the same bounds as `keySignerSlice`. `verifierArguments` also
  needs more than 20 signer bytes and room for the signature length after the signer.
- `verifierEncode` takes Shapella or later, the pointer and retained ranges of `keyGuard`,
  at most 65 words below the arguments and two in-bounds slices with offsets below `2 ^ 64`
  and lengths below 65536. `keyPayload` takes the parsed key and at most 50 words below
  the return address. It derives both slices.
- `keySigner` combines `keyGuard` with the runner, reads and memory limit of `keyVerifier`,
  requiring `p + 2 ^ 18 < 2 ^ 80`. `approvalRecovered` uses the interpreter runner and
  requires ECRECOVER ready at address 1, `SignatureAt`, a complete parse, a valid index and
  its ends array in memory at a base below `2 ^ 64`, with at most 37 words below the return address.
- `approvalOrder` takes Shapella or later, either signer return stack and at most 30 words
  below the return address of `_verifySorted`.
- `priorSlot` and `lastSlot` take Shapella or later, the corresponding order-check stack,
  at least 128 bytes of memory, retained ranges starting at 64 or later and at most
  25 words below the return address. `priorWeight` and `lastWeight` also require a
  total below a threshold smaller than `2 ^ 24`.
- `approvalLoop` assumes Shapella or later, ECRECOVER ready, canonical calldata with
  fewer than `2 ^ 61` signature bytes, a complete parse, its array in memory, a valid
  index and remaining count, and a state reading as the starting state. It takes at
  most nine words below the return address, a total below the installed threshold,
  memory at most `2 ^ 62 + total * 2 ^ 18` bytes and retained ranges between 128 and
  the free pointer within memory. `verifyApprovals` establishes these loop bounds from
  a nonempty parse, its initial frame and a positive threshold. Both take a continuation
  for the Boolean return that may assume `Checked` on success.
- `keyVerifier` assumes Shapella or later, a runner meeting `Runs`, a state reading as
  the starting state, memory below `2 ^ 80` bytes, retained facts from byte 32 on and at
  most 50 words below the return to `_recoverSigner`. It assumes the verifier address,
  call operands and complete `verifyCalldata` in memory. A failed call can give false
  even if a different call would satisfy `Accepting`. `keyReturnFromVerifier` starts with
  the encoded bytes and length at `0x33f8` and takes the return conditions of `keyExit`.
- `message_entry` takes `hfork` (Shapella or later), `hcode` (runtime bytecode), `hdata`
  (canonical ABI encoding), `hvalue` (zero), `hsender` (address), `hhash` (word) and `hsig`
  (fewer than `2 ^ 61` signature bytes). `message_entry_hypotheses` uses Shapella.
- `zero_threshold_return` assumes Shapella or later, the message stack at `_verifySorted`,
  zero threshold and the pointer bounds below. `zeroThreshold` assumes at least 100 gas
  and at most 1,000 words below the arguments and return address.
- `message_return` takes a Boolean, seven locals, return address and selector, with a free
  pointer at byte 64 in `[128, 2 ^ 64)`. `selectWord` takes at least 100 gas.
  `result_hypotheses` constructs frames with pointer 128 and 10,000 gas.
- `accepts_of_checked` assumes a complete parse and `Checked` from zero signer and weight
  for arbitrary verifier answers.

## `weighted_signatures`

`message_signed` and `op_signed` strengthen the success cases of `message_sound` and
`op_sound`. The same limits on state reads, gas, supplied hashes, installation and
account binding apply. A failed child call can still lead to refusal. The theorems
give no guarantee of acceptance or of the gas a call needs.

- `hfork` requires Fusaka or later, for P256VERIFY. `hcode`, `hdata`, `hvalue`,
  `hprecompile`, `hhash`, `hrun` and `herr` require the validator runtime, canonical
  calldata, zero value, no precompile dispatch, a word-sized hash and an error-free
  `processMessage` result. `message_signed` takes `hsender` and `hsig` (an address and
  fewer than `2 ^ 61` signature bytes). `op_signed` takes `hconstructor` and `hsize`
  (constructor values at the current target and fewer than `2 ^ 61` calldata bytes).
- `hready` (`Ready`) takes ECRECOVER, SHA-256 and P256VERIFY at their own addresses
  with no code there, `ZeroReady` at address zero, and code at both `FALLBACK_VERIFIER`
  and `CANARY`. These conditions apply to the whole call. The fallback account covers
  the probe after a passkey refusal. Code at the canary makes P256VERIFY decisive.
  The P-256 and WebAuthn limits of `P256KeyVerifier.accepts` apply unchanged.
- `VerifierCode` requires that the initial state supplies the exact runtime along
  EthLib's `Routes` and that the transaction maps the resulting code address to no
  active precompile. A delegation changes the code address but keeps the called
  account in the composite digest. The theorems identify no live deployment.
- `KeySigned` resolves the P-256 and composite runtimes. `MemberSigned` resolves
  address and P-256 members. For every other route, including another composite
  inside a composite, the only evidence is `Accepting` for that caller and payload,
  existential over gas, substate and a state with the same reads. Such a verifier
  may accept without checking a signature. Only members selected by the parsed
  entries must sign.
- The owner is identified by the installed weight at `signerId`. No theorem rules
  out collisions of the 160-bit identifier or proves who controlled a private key.
  The two `_hypotheses` witnesses run refusals in `P256KeyVerifier.exampleState`,
  with empty storage and code at the canary and fallback accounts. They exhibit
  compatible hypotheses, without exhibiting an accepted signature.

## The model and the trusted base

- Gas is counted as a natural number, as EthLib counts it before Glamsterdam. From Glamsterdam
  EthLib also meters state gas, which the theorems do not cover: there
  `authorization_revocation_registry`'s `storeGas` is what a write pays with gas counted as one
  number.
- The EVM is Ethereum's, as EthLib models its forks. A chain with another EVM is covered only as
  far as it runs the code's opcodes and the precompiles that the code calls (ECRECOVER; SHA-256
  and P256VERIFY) the same way, at the same gas.
- The theorems are about one message (`processMessage`): the effects of a transaction around it,
  such as its fee and nonce, are outside them. From Paris a message starts from the state it is
  given.
- Trusted: EthLib's interpreter, its gas schedule, its precompiles (its Keccak-256, ECRECOVER,
  SHA-256 and P256VERIFY among them) and its program logic, as the EVM's semantics; Lean's
  kernel; and each project's definitions.
- `composite_key_verifier`'s: `Spec.lean`, as the statement of what the contract accepts, with
  the definitions it uses from `bytecode_logic`
  (`BytecodeLogic/Bytes.lean`, and `BytecodeLogic/Erc7913.lean` for the call data and the result
  word); `Assumptions.lean`, as the statement of what a verifier accepts and of `RecoverReady`,
  with `BytecodeLogic/Messages.lean` for `VerifierMessage` and `PrecompileReady`;
  `AddressKeys.lean`, as the statement of a key of addresses and of the gas asked for it;
  `Settles.lean`, as the statement of what `verify_decides` assumes of the verifiers and of the gas
  asked for it.
- `p256_key_verifier`'s: `Spec.lean`, as the statement of what the contract accepts, with the
  same definitions of `bytecode_logic`; `Assumptions.lean`, as the statement of the P-256
  decision that a call makes (`p256Answers`, `FallbackAccepting`) and of `ZeroReady`, with
  `BytecodeLogic/Messages.lean` for `VerifierMessage`, `PrecompileReady` and `HasCode`; and
  `Gas.lean`, as the statement of the gas that `verify_decides_canary` asks.
- `authorization_revocation_registry`'s: `Spec.lean`, as the statement of what the registry
  reads, of what a call changes and of the signature of an issuer that holds no code, with
  `BytecodeLogic/Bytes.lean` and `BytecodeLogic/Erc7913.lean`; `Assumptions.lean`, as the
  statement of what an issuer's contract accepts and of `Authorized`, with
  `BytecodeLogic/Messages.lean` for `VerifierMessage`, `PrecompileReady` and `HasCode`; and
  `Gas.lean`, as the statement of the gas that the `_runs` theorems ask, with
  `BytecodeLogic/StorageGas.lean`.
- `weighted_validator` trusts `Code.lean` for `codeWith` and `Spec.lean` for `constructorValues`,
  ABI, storage, hashes, Merkle proofs, approvals and acceptance. It trusts `Config.lean`,
  `ConfigLists.lean`, `Lifecycle.lean`, `Install.lean` and `InstallPayload.lean` for the
  configuration ABI, storage layout, guards, list paths and effects, including
  `Decides`, with `SlotUpdate` and `CanStore` from
  `BytecodeLogic/StorageWrite.lean`. It shares `Bytes.lean`,
  `Erc7913.lean` and `Signatures.lean` with `composite_key_verifier`.
- `weighted_signatures` uses the three contracts' definitions, `WeightedSignatures/Spec.lean`
  for the joint signature conditions, and `BytecodeLogic/VerifierRoute.lean` for
  `VerifierCode`.
- Each `Code.lean`'s bytes are tied to the source by `check-contract.sh`, which needs Foundry, and
  to `CODE_HASH` by a build-time `#guard`, run by Lean's interpreter: a test, not a theorem.
  `composite_key_verifier`'s four constants of the digest are checked the same way, and so are
  the constants that `p256_key_verifier`'s and `authorization_revocation_registry`'s `Spec.lean`
  and `Assumptions.lean` write out, against the bytes of the code.
