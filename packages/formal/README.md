# Wallet proofs

Lean 4 proofs about the wallet contracts, on their runtime bytecode as `ethereum/EthLib`'s EVM
interpreter runs it. What is not proved is in [`LIMITATIONS.md`](LIMITATIONS.md).

Each `check-contract.sh` reads the wallet contracts' `deployments/addresses.json` with Python 3.
For each chain it compares the contract's `runtimeCodeHashes` entry with `CODE_HASH`, skipping
only a `null` entry. For `WeightedValidator` it checks the address and the per-chain hashes in
`CodeHash.lean` instead. Lean's interpreter checks those hashes against `codeWith imm` with
`constructorValues` at that address and the chain id as the cached deployment chain.
These checks use the manifest and make no RPC calls.

With Foundry and the contracts' dependencies installed, run the bytecode checks from this
folder. The full check also needs Lean via [elan](https://github.com/leanprover/elan).

```sh
composite_key_verifier/check-contract.sh
p256_key_verifier/check-contract.sh
authorization_revocation_registry/check-contract.sh
weighted_validator/check-contract.sh

(cd bytecode_logic && lake exe cache get)  # fetch the shared mathlib cache once
./check-all.sh                             # check all four contracts and build all six projects
```

## `bytecode_logic`

The projects share the contract-independent library `BytecodeLogic` in
`bytecode_logic/BytecodeLogic/`. Byte strings and big-endian numbers (`Bytes.lean`), the call
data and the result word of an ERC-7913 verifier (`Erc7913.lean`), the messages that a frame
sends (`Messages.lean`), the gas of a storage write (`StorageGas.lean`), ECDSA recovery and
ERC-7913 answers (`Signatures.lean`) are definitions only. The proofs cover the runtime a
verifier call reaches (`VerifierRoute.lean`), the arguments in the call data of `verify`
(`Calldata.lean`, `CalldataWords.lean`), the size of a returned word (`ReturnWord.lean`), words and bytes read as numbers (`Words.lean`,
`Reads.lean`, `ByteStrings.lean`), memory at offsets that are not numerals (`Memory.lean`,
`Writes.lean`), runs at any gas over steps monotone in gas (`Low.lean`, `Frames.lean`), runs that
end with no error (`Safe.lean`) up to `processMessage` (`Top.lean`), static messages, which write
no code (`StaticCodes.lean`), calls (`Call.lean`, `VerifierCall.lean`) and calls to precompiles
(`Precompile.lean`, `PrecompileCall.lean`), with ECRECOVER (`RecoverBytes.lean`, `RecoverCall.lean`),
SHA-256 (`Sha256Precompile.lean`, `Sha256Call.lean`) and P256VERIFY
(`P256Verify.lean`), the size of an account's code (`CodeSize.lean`), the EXTCODEHASH step
(`CodeHash.lean`), a copy of no return data
(`EmptyCopy.lean`), modular arithmetic on words (`Modular.lean`), copies of code and of memory
(`Copies.lean`), single-byte stores (`Mstore8.lean`), memory that no fact names (`Unnamed.lean`,
`Peek.lean`), data laid out at offsets that are not numerals (`Layout.lean`), reads and writes of
storage (`StorageRead.lean`, `StorageWrite.lean`, `SlotWords.lean`), logs (`Logs.lean`, and
`StaticLogs.lean` for those that a static call keeps), the return of a range that copies assemble
(`McopyReturn.lean`), addresses as words (`Addresses.lean`) and messages that move value
(`Value.lean`). It proves no end theorem.

## `composite_key_verifier`

`CompositeKeyVerifier.sol`'s runtime bytecode: 2,565 bytes, Keccak-256
`0x1193ae65577d74b8a3ed51b451e89fa2b524027440630d483b79ea142cac7985`, built with solc 0.8.36, the
optimizer at 1,000,000 runs, the legacy pipeline, EVM version Osaka and no metadata hash.

The end theorems, in the root module `CompositeKeyVerifier.lean`, are about EthLib's
`processMessage` on a message whose code is that bytecode, at every fork from Shapella, with gas
counted as a natural number:

- `verify_sound`: a call of `verify(key, hash, signature)`, ABI-encoded, with no value, at any gas,
  that ends without an error returns the word of acceptance (the selector `0x024ad318` in its high
  four bytes) or the word of refusal (`0xffffffff`), ends in a state that reads as the one it
  starts from (EthLib's `ReadsAs`: the same account, storage and transient storage at every
  address, and the same code at every code hash), and returns the word of acceptance only when
  the specification `accepts` holds, with `verifierAnswers` as what each ERC-7913 verifier
  answers. It takes that the transaction runs ECRECOVER at address 1, which holds no code
  (`RecoverReady`).
- `verify_sound_hypotheses`: a message, a state and a run for which every hypothesis of
  `verify_sound` holds.
- `accepts_addresses`: for a key whose members are all 20-byte addresses, `accepts` does not
  depend on what the verifiers answer, so that for such keys `verify_sound` says that the word of
  acceptance comes only with signatures that ECDSA recovery takes to enough members.
- `verify_decides_addresses`: for a key whose members are all 20-byte addresses (`AddressKey`),
  the same call with `verifyGas key` gas at least (3000, and 9500 per member), a gas that is a
  word, room for one more frame and `RecoverReady` ends without an error, in a state that reads
  as the one it starts from, and returns the word of acceptance when `accepts` holds and the word
  of refusal when it does not.
- `verify_decides_addresses_hypotheses`: a message, a state and a key of one address for which
  every hypothesis of `verify_decides_addresses` holds.
- `verify_decides`: for every key, when each verifier settles with `need` gas on each call data that
  the call can send it (`VerifiersSettle`: the call data of `verify` with the rest of a member
  longer than 20 bytes, the digest and the signature of an entry for that member), the same call
  with `verifyGasWith need key signature` gas at least (a closed formula in `need`, the key's count
  of members and the sizes of the key and the signature), a gas that is a word, room for one more
  frame and `RecoverReady` ends without an error, in a state that reads as the one it starts from,
  and returns the word of acceptance when `accepts` holds, with `verifierAnswers` as what each
  verifier answers, and the word of refusal when it does not.
- `verify_decides_hypotheses`: a message, a state, a key with a member longer than 20 bytes, whose
  verifier holds no code, and a signature with an entry for that member, for which every
  hypothesis of `verify_decides` holds.
- `verify_accepts_example`: a message, a state, a key and a signature for which `accepts` holds
  and the call ends without an error and returns the word of acceptance, by `verify_decides`: the
  key's one member names a verifier whose code returns the word of acceptance for every call.
- `verify_refuses_malformed_header`: the same call, whose key has fewer than two bytes, a
  threshold (its first byte) of `0`, or a threshold above its count (its second byte), with 1700
  gas at least, ends without an error, returns the word of refusal, and leaves the state and the
  substate as the message starts them. `accepts` refuses that key, for every account and every
  answer of the verifiers.
- `verify_refuses_empty_key`: the same for the empty key, which shows that its hypotheses hold.
- `verify_refuses_empty_signature`: a call of `verify(key, hash, "")`, with no value and 400,000
  gas at least, ends without an error, returns the word of refusal, and leaves the state and the
  substate as the message starts them, for every key. `accepts` refuses the empty signature.

Their axioms are pinned with `#print axioms`: `propext`, `Classical.choice` and `Quot.sound`.

The trusted part is definitions only:

- `bytecode_logic/BytecodeLogic/Bytes.lean`: the byte helpers that `Spec.lean` uses (`beBytes`,
  `word`, `beAt`, `zeros`, `slice`); `bytecode_logic/BytecodeLogic/Erc7913.lean`: the call data of
  `verify` (`verifyCalldata`) and its result word (`resultWord`);
  `bytecode_logic/BytecodeLogic/Messages.lean`: the messages that the code's STATICCALL sends
  (`VerifierMessage`) and a precompile that the transaction runs at its address
  (`PrecompileReady`).
- `Code.lean`: the bytecode, as one number, and its hash. `check-contract.sh` checks that they are
  what `forge inspect` gives for the contract that `CONTRACT` names, and its hash; `CodeHash.lean`
  checks, as it builds, that EthLib's Keccak-256 of the bytes is that hash.
- `Spec.lean`: the digest that members sign (with EthLib's Keccak-256), the parse of a key's
  members and of a signature's entries, ECDSA recovery through EthLib's ECRECOVER, the call of an
  ERC-7913 verifier (as `answers`, what each verifier answers), and the decision, `accepts`,
  written from the format the contract documents. `CodeHash.lean` checks, as it builds, that the
  digest's four constants are the Keccak-256 of the strings the source hashes.
- `Assumptions.lean`: what it is for a verifier to accept call data (`Accepting`,
  `verifierAnswers`), and the hypothesis on ECRECOVER (`RecoverReady`, `PrecompileReady` at
  address 1).
- `AddressKeys.lean`: a key whose members are all addresses (`AddressKey`), and the gas that
  `verify_decides_addresses` asks for it (`verifyGas`).
- `Settles.lean`: what `verify_decides` assumes of the verifiers (`VerifierSettles`, on given call
  data, and `VerifiersSettle`, on the call data that a call can send them, with `memberOffset`,
  the byte at which a member starts, and `keyMember`, the member), a bound on the memory that the
  call reaches (`memoryTop`), and the gas that `verify_decides` asks (`verifyGasWith`).

The proofs, in `CompositeKeyVerifier/Proofs/` with the lemmas of `bytecode_logic`, run the bytecode
step by step with EthLib's rules over frames that know a few ranges of memory, at any gas: a
segment either reaches its end with some gas or stops with an error.
`Proofs/Refusal.lean` and `Proofs/Empty.lean` give the refusals; `Proofs/TopLoop.lean` and the
induction over the loop of `_verify` (`Proofs/Induction.lean`) take the check of each member as
`MemberCheck`; `Proofs/RecoverCheck.lean` (ECRECOVER, for a 20-byte member) and
`Proofs/LongCheck.lean` (the encoding of the call data in `Proofs/Encode.lean`, and the STATICCALL
in `Proofs/VerifierBlock.lean`, for a longer member) prove it; `Proofs/Sound.lean` joins them.
`bytecode_logic`'s `StaticCodes.lean` proves that a static message writes no code, so that a
verifier's message ends in a state that reads as the one it starts from. `Proofs/Answers.lean`
proves that a verifier with no code, at an address mapped to no precompile, is not `Accepting`.
`Proofs/ExactLoop.lean` and `Proofs/ExactTop.lean` run the same loop with its gas counted, for a key
of addresses, with the check of `Proofs/RecoverExact.lean`: the run sends only messages to
ECRECOVER, on which `processMessage` never aborts. `Proofs/ExactAll.lean` and
`Proofs/ExactAllTop.lean` run the loop with its gas counted for every key, with the checks of
`Proofs/ExactAllCheck.lean`: that of an address, and that of a longer member
(`Proofs/ExactLong.lean`), whose verifier settles on the call data it is sent, so that
`processMessage` never aborts on the messages of either (`Proofs/ExactLongRunner.lean`). The free
memory pointer moves with each check of a longer member; the loop bounds it, and the size of memory,
from the bytes of the key and the signature read so far, and pays every growth of memory from the
price of `memoryTop` bytes.
`Proofs/ExactAllSettles.lean` proves that a verifier with no code settles on any call data.
`Proofs/Example.lean` runs, with EthLib's rules, a verifier of 39 bytes that returns the word of
acceptance for every call, and proves that it settles on any call data and is `Accepting` every
call data, in a state that holds it at `0x1000`; `verify_accepts_example` runs `verify_decides`
with it.

## `p256_key_verifier`

`P256KeyVerifier.sol`'s runtime bytecode: 4,466 bytes, Keccak-256
`0x8fbf2a15f491b36270cd29510f1cefb0af87452b08b17c42f71b19f9be4e5518`, built as
`composite_key_verifier`'s.

The end theorems, in the root module `P256KeyVerifier.lean`, are about EthLib's `processMessage`
on a message whose code is that bytecode, at every fork from Fusaka, the first with P256VERIFY at
`0x100`, with gas counted as a natural number:

- `verify_sound`: a call of `verify(key, hash, signature)`, ABI-encoded, with no value, at any gas,
  that ends without an error returns the word of acceptance or the word of refusal, ends in a
  state that reads as the one it starts from, and returns the word of acceptance only when the
  specification `accepts` holds, with `p256Answers` as the P-256 decision: P256VERIFY's, or, when
  `CANARY` holds no code, also the fallback verifier's. It takes that the transaction runs
  SHA-256 at address 2 and P256VERIFY at `0x100`, which hold no code (`PrecompileReady`), that
  address 0 holds no code and runs no precompile (`ZeroReady`), and that the fallback verifier
  holds code.
- `verify_sound_hypotheses`: for every key, hash and signature within the bounds of
  `verify_sound`, a message, a state and a run for which each of its hypotheses holds.
- `accepts_canary`: with code at `CANARY`, `p256Answers` is P256VERIFY's decision, so that
  `verify_sound` says that the word of acceptance comes only with what `accepts` accepts with
  EthLib's P256VERIFY.
- `verify_decides_canary`: with code at `CANARY` and at the fallback verifier, the same call with
  `verifyGas signature` gas at least (18,700 for a signature of 64 bytes; for any other, 42,300, 4
  per byte of the signature and twice the price of the memory that the call reaches), a gas that
  is a word, room for one more frame and the two precompiles ends without an error, in a state
  that reads as the one it starts from, and returns the word of acceptance when `accepts` holds
  with P256VERIFY's decision and the word of refusal when it does not.
- `verify_decides_canary_hypotheses`: for every key, hash and signature within the bounds of
  `verify_decides_canary`, a message and a state for which each of its hypotheses holds.

Their axioms are pinned with `#print axioms`: `propext`, `Classical.choice` and `Quot.sound`.

The trusted part is definitions only, with those of `bytecode_logic` that
`composite_key_verifier` also trusts (`Bytes.lean`, `Erc7913.lean`, `Messages.lean`):

- `Code.lean`: the bytecode and its hash, checked as `composite_key_verifier`'s are.
  `CodeHash.lean` also checks, as it builds, that the constants that `Spec.lean` and
  `Assumptions.lean` write out are the bytes that the code holds.
- `Spec.lean`: what the contract accepts (`accepts`): a key of 64 bytes, `x ‖ y`, both below `p`
  and on P-256; a signature of 64 bytes, `r ‖ s`, over the SHA-256 of the hash, or any other
  length as a passkey's, `r ‖ s ‖ L ‖ authenticatorData ‖ tail`, over the WebAuthn message of the
  client data that the contract builds from the hash and the tail; `s ≤ ⌊n / 2⌋`; and the P-256
  decision as a parameter, with EthLib's P256VERIFY as `precompileValid`.
- `Assumptions.lean`: the addresses that the code names (`CANARY`, `FALLBACK_VERIFIER`), address
  0 (`ZeroReady`), and the decision that the call makes (`p256Answers`): P256VERIFY's, or the
  fallback verifier's when `CANARY` holds no code. That an address holds code is `bytecode_logic`'s
  `HasCode`, in `BytecodeLogic/Messages.lean`.
- `Gas.lean`: the gas that `verify_decides_canary` asks (`verifyGas`).

The proofs, in `P256KeyVerifier/Proofs/` with the lemmas of `bytecode_logic`, run the bytecode
block by block. A block that sends no message is one triple over steps monotone in gas, which
gives both a run with its gas counted and a run from any gas. A block that calls a precompile or
the fallback verifier is proved twice: at any gas, as `Safe` (a run either ends in an error or
meets the block's postcondition), for `verify_sound`; and with its gas counted, for
`verify_decides_canary`, whose run sends only messages to precompiles, on which `processMessage`
never aborts.
`Proofs/Entry.lean` is the dispatcher and the ABI decoder, `Proofs/Key.lean` the decoding and the
check of the key, `Proofs/Body.lean` the body of `verify` around the two branches and
`Proofs/Return.lean` the return of the result word. `Proofs/SignatureSafe.lean` and
`Proofs/Signature.lean` are Solady's `P256.verifySignature`: the call of P256VERIFY and, when it
returns nothing and `CANARY` holds no code, that of the fallback verifier.
`Proofs/BrowserRun.lean` is the branch of a 64-byte signature: the SHA-256 of the hash
(`Proofs/Browser.lean`), the check of the curve (`Proofs/BrowserDigest.lean`) and
`verifySignature`. `Proofs/Passkey.lean` is the branch of any other signature: the length checks
of `_verifyPasskey` and the client data and the authenticator data that it lays out in memory
(`Proofs/PasskeyStart.lean`, `Proofs/PasskeyLayout.lean`, with the Base64 encoding of the hash in
`Proofs/Base64.lean`), `WebAuthnValidation.verify` (`Proofs/WebauthnStart.lean`,
`Proofs/WebauthnRunReturn.lean`), Solady's `WebAuthn.verify` with its two calls of SHA-256
(`Proofs/Solady.lean`, `Proofs/SoladyRun.lean`), and `hasPrecompileOrVerifier` after a refusal
(`Proofs/Probe.lean`). `Proofs/Top.lean` joins the branches into the end theorems and bounds the
gas of each path by `verifyGas`; `Proofs/Example.lean` gives the message and the state of the
`_hypotheses` theorems.

## `authorization_revocation_registry`

`AuthorizationRevocationRegistry.sol`'s runtime bytecode: 2,447 bytes, Keccak-256
`0x5a93f9fbc9de24c9d2b5fe7e9fd81ac3b59a8bb6919977a844c24227b7d58804`, built as
`composite_key_verifier`'s.

The end theorems, in the root module `AuthorizationRevocationRegistry.lean` and in
`AuthorizationRevocationRegistry/Runs.lean`, are about EthLib's `processMessage` on a message
whose code is that bytecode, at every fork from Shapella, and from Dencun, the first with MCOPY,
for `eip712Domain` and for the theorems about every call, with gas counted as a natural number.

At any gas, for a call that ends without an error:

- `called`: the call moved no value, and it left a state that reads as the one it started from and
  the logs it started with, or it was one of three: `revoke`, which revokes the identifier of its
  argument for the caller (`Revokes`); `revokeBySig`, with a signature that authorizes the
  revocation (`Authorized`), which revokes the identifier for the issuer; or `advanceEpoch`, which
  advances the caller's epoch (`Advances`).
- `revoked_changes`: what the registry reads as a revocation (`isRevoked`) changes only by
  `revoke` or an authorized `revokeBySig` at the slot of that revocation, which leave it revoked,
  or by `advanceEpoch` for a caller whose epoch is kept at that slot, a collision of Keccak-256.
- `revocation_stays`: a revoked identifier stays revoked, unless the call is `advanceEpoch` for a
  caller whose epoch is kept at the slot of that revocation.
- `epoch_changes`: the epoch that the registry reads for an issuer (`epochOf`) changes only by
  `advanceEpoch` for a caller whose epoch is kept at the issuer's slot, which adds one, or by
  `revoke` or an authorized `revokeBySig` of a revocation kept at that slot.
- `no_value`, `no_function`: a call that moves value, whose data is shorter than a selector, or
  whose selector is that of none of the eight functions, ends with an error.
- `currentEpoch_sound`, `status_sound`, `revoked_sound`, `revokeTypehash_sound`,
  `eip712Domain_sound`: a call of a view returns what the specification reads in the state it
  starts from (the epoch, the revocation, both as `statusOutput`, the type hash, the fields of
  the EIP-712 domain as `domainOutput`), and ends in a state that reads as that state, with the
  logs it started with. The three that take arguments hold them whole, the first an address.
- `revoke_sound`, `advanceEpoch_sound`: the call returns nothing, or the epoch it reaches, and has
  the effect that `Revokes` or `Advances` states: one word of the registry's storage changes,
  everything else of the state reads as before, and one log follows the logs that were there.
  `revoke` holds a whole argument.
- `revokeBySig_sound`: the call holds an issuer that is an address and a signature that lies
  within the call data, returns nothing, was authorized, and revokes the identifier for the
  issuer. `Authorized` is over the EIP-712 hash of the revocation (`digest`), for the chain of the
  block and the account that runs the code: the issuer's ECDSA signature when the issuer holds no
  code (`ecdsaAuthorizes`: 65 bytes, `v` 27 or 28, `s` in the lower half, recovered by EthLib's
  ECRECOVER to the issuer, which is not address 0), and an ERC-1271 acceptance by the issuer's
  contract when it holds code (`ContractAccepting`). It takes that the call data is shorter than
  `2 ^ 32` bytes and that the transaction runs ECRECOVER at address 1, which holds no code
  (`PrecompileReady`), as `called` and the three theorems after it do.

With enough gas, for the canonical call of each function:

- `currentEpoch_runs`, `status_runs`, `revoked_runs`, `revokeTypehash_runs`, `eip712Domain_runs`:
  the call ends without an error and returns the same result, with 5,184 gas at least for the
  three that read storage (`VIEW_GAS`), 194 for `REVOKE_TYPEHASH` and 966 for `eip712Domain`.
- `revoke_runs`, `advanceEpoch_runs`: in a frame that may write, for an account that the state
  holds, and for `advanceEpoch` a caller whose epoch is below `2 ^ 64 - 1`, the call ends without
  an error and has the function's effect, with `revokeGas fork` or `advanceEpochGas fork` gas at
  least: 4,110 or 9,641, and `storeGas fork` for the write, 22,100 before Glamsterdam.
- `revokeBySig_runs`: the same for the ECDSA signature of an issuer that holds no code, with room
  for one more frame and `revokeBySigGas fork` gas at least, 14,636 and `storeGas fork`.
- `runs_hypotheses`, `sound_hypotheses`, `revokeBySig_hypotheses`, `revoked_changes_hypotheses`,
  `epoch_changes_hypotheses`, `revocation_stays_hypotheses`: a message, a state and, where a
  theorem takes one, a run for which the hypotheses of the theorems above hold;
  `revokeBySig_hypotheses` takes a signature that authorizes the revocation.

Their axioms are pinned with `#print axioms`: `propext`, `Classical.choice` and `Quot.sound`.

The trusted part is definitions only, with those of `bytecode_logic` (`Bytes.lean`;
`Erc7913.lean` for `encodeBytes`; `Messages.lean` for `VerifierMessage`, `PrecompileReady` and
`HasCode`; `StorageGas.lean` for `storeGas`):

- `Code.lean`: the bytecode and its hash, checked as `composite_key_verifier`'s are.
  `CodeHash.lean` also checks, as it builds, that each selector, topic and type hash that
  `Spec.lean` and `Assumptions.lean` write out is the Keccak-256 of the string it stands for and a
  word that the code holds.
- `Spec.lean`: the selectors and the canonical call data of each function; where the registry
  keeps a revocation and an epoch (`revokedSlot`, `epochSlot`, by Solidity's layout of mappings)
  and what it reads there (`isRevoked`, `epochOf`); what a call changes (`Writes`, `Revokes`,
  `Advances`, with the logs `Revoked` and `EpochAdvanced`); the EIP-712 hash that an issuer signs
  (`digest`) and the signature of an issuer that holds no code (`ecdsaAuthorizes`); and what the
  views return (`statusOutput`, `domainOutput`).
- `Assumptions.lean`: the call data of ERC-1271's `isValidSignature`, what it is for an issuer's
  contract to accept it (`ContractAccepting`), and what it is for a signature to authorize a
  revocation (`Authorized`).
- `Gas.lean`: the gas that the `_runs` theorems ask.

The proofs, in `AuthorizationRevocationRegistry/Proofs/` with the lemmas of `bytecode_logic`, run
the bytecode block by block, each block that sends no message as one triple over steps monotone
in gas. `Proofs/EnterStart.lean` and `Proofs/Enter.lean` are the dispatcher, from the first
instruction to each function, and `Proofs/NoValue.lean` and `Proofs/NoFunction.lean` its two
reverts. `Proofs/Typehash.lean` and `Proofs/DomainBody.lean` are the two views that read no
storage (`Proofs/EnterView.lean`); `Proofs/CurrentEpoch.lean`, `Proofs/Status.lean` and
`Proofs/Revoked.lean` those that read it, with their decoder (`Proofs/ViewShapes.lean`,
`Proofs/AddressArgument.lean`), joined in `Proofs/Views.lean`. `Proofs/RevokeCore.lean` is
`_revoke`, the write and the log (`Proofs/WriteShapes.lean`), which `revoke` and `revokeBySig`
reach (`Proofs/RevokeBody.lean`); `Proofs/AdvanceBody.lean` is `advanceEpoch`;
`Proofs/Writes.lean` joins them. A write that the frame may not make, as in a static call, ends
the run with an error (`bytecode_logic`'s `StorageWrite.lean`).
`Proofs/Authorize.lean` is the check of the signature in `revokeBySig`, proved twice, at any gas
and with its gas counted: the decoder of the signature (`Proofs/SigDecode.lean`,
`Proofs/SigDecodeCanonical.lean`), the three hashes of the EIP-712 digest
(`Proofs/RevocationDigest.lean`), then, by the size of the issuer's code, the call of ECRECOVER
and the comparison with the issuer (`Proofs/IssuerInput.lean`, `Proofs/IssuerCall.lean`,
`Proofs/IssuerReturn.lean`, `Proofs/IssuerMismatch.lean`, `Proofs/IssuerInvalid.lean`,
`Proofs/IssuerEoa.lean`), or the STATICCALL of `isValidSignature` and the test of its answer
(`Proofs/IssuerRequest.lean`, `Proofs/IssuerContract.lean`). Both calls are static, and a static
call keeps the logs (`bytecode_logic`'s `StaticLogs.lean`). `Proofs/RevokeBySig.lean` and
`Proofs/Signed.lean` join the check and the write. `Proofs/Effects.lean` derives, from `Writes`,
`Revokes` and `Advances`, what a call keeps of the two readings; `Proofs/Top.lean` proves `called`
and the three theorems after it; `Proofs/Example.lean` gives the message and the state of the
`_hypotheses` theorems, which `Proofs/Hypotheses.lean` proves.

## `weighted_validator`

The compiler's runtime template `CODE` for `WeightedValidator.sol` has 15,703 bytes, Keccak-256
`0xa2d19ec1acc0ad222cc321fc8eef4362a48a26387c08cc5218d4e51f6c9db48b`. The build uses solc
0.8.36, one million optimizer runs, the legacy pipeline, Osaka and no metadata hash.

The compiler leaves five EIP712 words zero. The constructor returns `codeWith imm` with
`constructorValues` at the deployment address. To check a deployment, read its runtime with
`eth_getCode` and extract five 32-byte big-endian words at zero-based byte offsets 11191
(separator), 11224 (address), 11259 (deployment chain id), 11339 (name hash) and 11377
(version hash). Zero just those ranges and compare the entire result with `CODE` or its hash
above. For `constructorValues`, also compare the address and deployment chain id, hash the
UTF-8 strings `WeightedValidator` and `0.0.1` with Keccak-256 and check the separator against
Keccak-256 of `domainBytes` for that address and chain id. The current chain id can differ.

`check-contract.sh` checks the offsets against solc's immutable references by declaration name.
`message_entry`, `message_refusal`, `message_sound` and `op_entry` hold for every five words.
`runtimeDest` proves that the opcode scan skips their bytes. The step proofs use `runtimeByte`
and `runtimePush` outside the cache region. Inside it, `fixedByte` and `fixedPush` cover instructions
between the five operands. `cacheWords` reads the operands themselves. The chain-bound proof
uses `constructorValues` to relate those words to the current address and deployment chain.

The configuration theorems in `Edits.lean`, `LifecycleResults.lean` and `Installation.lean` start at
`processMessage` on Shapella or later with zero value, canonical calldata, no precompile
dispatch and arbitrary immutable words. Writes require a nonstatic message to an existing
account. Their trusted specifications are `Config.lean` (packed storage, calls, guards,
hash transitions and `Decides`), `ConfigLists.lean` (predecessor and removal),
`Lifecycle.lean` (bytes arguments, list path and deletion), `Install.lean` (installation
guards and ordered writes) and `InstallPayload.lean` (canonical ABI for the two arrays,
threshold and salt), with `SlotUpdate` and `CanStore` from `BytecodeLogic/StorageWrite.lean`.

Each `Decides` result states what every error-free call does at any gas. It also proves an
actual run given enough gas, with REVERT exactly when the guard fails and empty output on
success. Each `SlotUpdate` fixes the new word and preserves every other storage key at
every address. Keys use the caller and, for an owner, its id. The order of writes specifies
even coinciding keys. Logical isolation of distinct mapping entries requires distinct keys.

- `setThreshold_sound` accepts a positive threshold at most the live total, even the old
  threshold. It replaces the threshold and advances both hashes.
- `addOwner_sound` requires a live root, a fresh unmarked id other than zero and the caller,
  positive weight, space below 256 owners and a total fitting 24 bits. It prepends the
  record, adds the weight and increments the count.
- `setWeight_sound` requires a live root, a positive old and new weight and a checked
  replacement total covering the threshold. It replaces the weight and total and advances
  the install hash only on an increase.
- `removeOwner_sound` requires a live owner, a positive count and positive remaining total
  covering the threshold. It follows `Located` to splice out a non-head owner, or moves
  the head. It subtracts the weight, decrements the count, clears the record and marks it
  removed. The predecessor search has no fixed length limit.
- `onUninstall_sound` takes any bytes argument shorter than `2 ^ 61` bytes. A zero total
  leaves reads unchanged. Otherwise `Linked` gives the finite path of distinct owner slots
  to the caller. The loop clears those records, then the header and both hashes. Off-list
  removal marks at separate keys survive.
- `onInstall_initialized` rules out an error-free install over a nonzero total for any
  bytes argument shorter than `2 ^ 61` bytes. It proves REVERT from 5000 gas.
- `onInstall_sound` covers canonical arrays of equal length from zero through 256,
  with the storage separation in `Separated`. A successful install needs a zero starting
  total, at least one owner, positive weights, a 24-bit sum and a positive threshold at
  most that sum. Each id must be nonzero, different from the caller, unused and unmarked.
  Two owners at the same storage key fail the second lookup. Both hashes become the
  Keccak-256 of the inner payload. The loop prepends each owner in input order, so the
  last supplied id becomes the head and the first points to the caller. The header
  records the sum, threshold and array length. The proof follows both array decoders,
  both re-encoding loops, the payload comparison and the storage loop by induction.

All four edits advance the configuration hash. Each hash update is Keccak-256 of that
hash's previous word followed by Keccak-256 of the entire call. Neither a different digest
nor collision freedom is asserted. The corresponding `_hypotheses` theorems exhibit
Shapella runs. A separate `#guard` in `Installation.lean` checks a successful two-owner
install with Lean's interpreter. See `LIMITATIONS.md` for the gas bounds and state assumptions.

For `isValidSignatureWithSender`, `message_sound` proves that every error-free call under
the hypotheses in `LIMITATIONS.md` preserves the starting state's reads and returns the
refusal word or the ERC-1271 success word. Success implies `accepts` for the caller's
installed configuration and the supplied hash and signature. The proof covers arbitrary
gas. It gives no guarantee that a valid signature succeeds.

`message_refusal` proves that when the caller's threshold
is zero or the signature is empty, every error-free `processMessage` run returns the refusal
word and leaves a state that reads as the starting state. `message_refusal_hypotheses` gives
an error-free run on Dencun with empty storage and an empty signature.

For `validateUserOp`, `op_sound` proves that every error-free run preserves state reads and
returns either one (refusal) or zero with `acceptsOp` for the caller's installed configuration.
It takes the supplied user operation hash as given. It does not assert that every valid
signature succeeds. `op_sound_hypotheses` gives a Dencun call with a zero threshold.

`op_entry` proves that at any gas the dispatcher and ABI decoder
either stop with an error or reach the body with the tuple at byte 68 and the supplied
hash, preserving state and substate. `op_entry_hypotheses` gives a Shapella call.

From that frame, `operationFinal` proves that at any gas execution fails or reaches
`0x1a8c` with `finalHash` and a state that reads as the initial state. `operationStorage`
reads the caller's threshold and install hash. `opNonce` and `opMode` identify the nonce
and its replayable bit. At the first call to `_hashForMode`, `replayHash` hashes the
domain without a chain id. `chainHash` uses the cached separator on the deployment chain
and rebuilds it on a different chain. The free-memory pointer is 384 after the replayable
path and 256 after either chain-bound path. The five operation type hashes are constants in
`Spec.lean`. The interpreter checks them against their strings in `CodeHash.lean`.

`operationCalls` continues from `0x1a8c` to `0x1ae3` at any gas. It decodes the sender and
the dynamic call data, copies the bytes and hashes them without the trailing zero word.

`proposalLayout` writes the six proposal words. `proposalStruct` hashes them and enters
`_hashForMode` at `0x245b`. `proposalReplay` returns at `0x1b54` with the free pointer at 736.

`proposalChain` returns there with the pointer at 480 on both cache paths. `operationProposal`
joins these steps from `0x1a8c` and proves that an error-free return carries `proposalHash`.

`opSignature` locates the signature in the packed tuple. From `0x1b54`, `operationDispatch` passes
both hashes and the signature to `_verifyOperations` at `0x247f` for the `0xff` prefix and to
`_verifyUserOp` at `0x256e` otherwise, including an empty signature. `operationReturn` takes the
Boolean at `0x1bf9` or `0x1c2e` through RETURN, with zero for success and one for refusal.

In `_verifyUserOp`, `opZeroThreshold` returns false and `opParseEntry` takes a nonzero threshold
to `_approvalEnds` at `0x2e33`. From there, `opParseToLoop` proves that an error-free run
returns false for an empty array or enters the loop at `0x25f7` with a complete nonempty parse,
each approval end in memory and `proposalSigners` allocated for every approval except the last.
`opApprovalEnds` uses the same counting and filling loops as the message path. `opArrayBounds`
bounds both arrays and the maximum total of 24-bit weights from the signature size.

`opLoopGuard` selects the prior or final branch. `opPriorCall` and `opLastCall` reach
`_approval` at `0x2f25` with the corresponding index and the proposal or final digest on the stack.
From the recovery return at `0x2623`, `opPriorStep` checks strict ordering, writes the signer
to the indexed slot and adds its positive weight. Bad ordering and zero weight revert.
From the final recovery return at `0x273b`, `opLastStep` refuses a zero signer or weight and
uses `opFinish` to count the final signer once. Given the recovery result and filled prefix,
success establishes `OpChecked.last`. `opCheckedLast` derives the count, pointer and arithmetic
bounds from the parse and the sum of the installed weights. `opApprovals_of_checked` proves
that a complete parse and the local checks in `OpChecked` imply `opApprovals`.

`approvalRecovered` takes the signature at its calldata offset and the array at its allocated
base. At both operation call sites a nonzero result identifies the indexed signer and proves
`confirmed` for the supplied digest. `opLoop` carries the filled prefix, its weight sum and
the previous signer through every prior iteration. It bounds memory growth by the number
of approvals processed, including those checked after the threshold has been reached.

At `0x256e`, `opVerifyUserOp` proves that an error-free return preserves reads and is false
or implies `opApprovals` for the supplied signature slice. The direct path checks the entire
signature and returns at `0x1c2e`. The batch path checks the suffix and returns at `0x255e`.

At `0x2ccb`, `opMerkleRoot` proves that a successful return establishes `merkleProof`.
A short header or truncated sibling list returns three zeros. `opMerkleFold` reads each
counted sibling and `opMerklePair` hashes the smaller word first. The cursor advances by
32 bytes per sibling and the free pointer by 96. A mismatch returns false with the declared
root and the offset after the siblings.

From `0x247f`, `opBatchRoots` proves that `_verifyOperations` refuses or reaches `0x24cc`
with the final proof at offset one and the proposal proof immediately after it. `opBatchHashes`
hashes each root with its own type hash and the domain without a chain id. `opBatchSlice`
passes the bytes after both proofs to `_verifyUserOp`. `opVerifyOperations` combines these
steps and proves that a true return at `0x1bf9` implies `batchApprovals`.

The bytecode proofs also cover these segments:

- `message_entry` runs the dispatcher and decoder at any gas. It reaches the function body
  with the decoded arguments and unchanged state and substate, or stops with an error.
  `message_entry_hypotheses` gives a call satisfying its hypotheses.
- `bodyAny` follows both storage reads for the caller, extracts the packed threshold and
  computes `runtimeDigest` with the install hash. It reaches `_verifySorted` or fails.
  `enterParseAny` takes the nonzero threshold branch to `_approvalEnds`. `emptyParse`
  follows both empty loops and the zero approval count to the Boolean refusal.
- For nonempty signatures, `approvalEnds` runs both loops at any gas. At both call sites
  `approvalLength` returns the distance to the next approval or zero on a malformed entry.
  `countApprovals` counts a complete parse or follows the empty-array exit to refusal.
  `fillLoop` writes the end offsets of that same parse. On reaching the approval checks,
  `Ends.spec` gives `Parsed` and bounds the count by one approval per 26 signature bytes.
- `approvalCall` follows both calls of `_approval` from the loop head, including the final
  approval. `Ends.lookup` identifies the parsed approval between consecutive offsets.
  `approvalStart` and `approvalEnd` read the array and check the slice bounds.
  `approvalSignerEntry` joins those reads to `signerEntry` for any index in the parse.
- `signerEntry` follows a parsed approval from `_recoverSigner` through the tag check in
  `_approvalSigner`. A wallet passes the 65 bytes after the tag to `tryRecoverCalldata`.
  For a key, `keySignerSlice` reads the two-byte length and selects the signer at `0x3230`.
- `walletInput` saves the free pointer and writes the digest, v, r and s for ECRECOVER.
  `walletCall` runs GAS and STATICCALL through the return to `0x33e0`, keeping the array
  outside the output buffer. `walletSigner` covers the wallet path from `_recoverSigner`
  to the caller in `_verifySorted`. A successful call yields `recovered` of the parsed
  signature. A failed call yields zero. Both paths restore the free pointer and preserve
  the approval offsets and the state's reads.
- `keyGuard` runs from `_recoverSigner` through the key hash and the caller's weight
  check. `keyCopy` and `keyHash` hash the parsed signer, `keySlot` computes the nested
  mapping slot, and `keyWeight` reads its low 24 bits. Zero weight returns zero. Only
  positive weight reaches `_verifiesKey` at `0x3256`.
- `verifierSlice` and `verifierArguments` read the signer again, take its first 20 bytes
  as the verifier and pass the rest, the digest and the signature to the encoder at `0x32d5`.
- `verifierEncode` runs the encoder from `0x32d5` to `0x33f8`. `verifierHead`, `verifierBytes`
  and `verifierOffsets` write the arguments, including the padding of both dynamic values.
  `verifierPayload` joins those runs. `verifierFinish` writes the length, free pointer and
  selector. `verifierLayout` identifies the bytes as `verifyCalldata`. `keyPayload` supplies
  both slices from the parsed approval.
- Given the encoded call in memory at `0x33f8`, `keyReturnFromVerifier` covers the return
  to `_verifySorted`. `verifierOperands` reads the length, then `keyVerifier` runs GAS and STATICCALL at `0x3428`
  and `0x3429`. `verifierResult` checks the flag, size and selector. A true result at
  `0x2ff3` implies `confirmed`. `keyExit` returns the signer hash or zero to the caller.
- `keySigner` joins the guard, encoding, verifier call and return. A nonzero result is the
  signer hash of a positive-weight key with a confirmed signature. `keyLengths` and
  `keyMemory` bound the allocation. `approvalRecovered` covers both kinds of approval
  from `_approval` at `0x2f25` through the return to `_verifySorted`.
- `approvalOrder` checks the low 160 bits at both signer returns. A non-increasing
  address reaches refusal at `0x223b`. A larger address reaches the weight lookup
  at `0x2a4b` or, for the final approval, `0x2b30`.
- `priorSlot` and `lastSlot` compute the owner slot. `priorWeight` and `lastWeight` read
  its low 24 bits and refuse zero weight. The new total must stay below the threshold
  before the last approval and reach it on the last.
- `approvalLoop` follows the loop from `0x29e4` to `0x223b`. Each continuing iteration
  adds at least one to the total, so the 24-bit threshold bounds memory growth.
  `verifyApprovals` starts with the array from `approvalEnds` and zero signer and weight.
  A true return implies `Checked` for every approval.
- `zero_threshold_return` runs the zero threshold branch from `_verifySorted` to the refusal
  word or an error at any gas.
- `message_return` runs the code from the Boolean result of `_verifySorted` to the ERC-1271
  word or an error. On success it preserves the state and substate of that frame.
  `result_hypotheses` constructs frames for both Boolean results and the zero threshold branch.
- `accepts_of_checked` is an induction on the approvals. Given a complete parse and the local
  signer and weight checks, it proves `accepts` for any number of approvals.

`runtimeDigest_eq` identifies the runtime digest with `digest` by definition. Both use
Keccak-256 of the UTF-8 bytes of the name and version. `CodeHash.lean` checks the two
hashes against their documented values at build time. `message_sound_hypotheses` uses
the error-free Dencun refusal run.

## `weighted_signatures`

`WeightedSignatures.lean` joins three runtime proofs. At any gas from Fusaka, with the
accounts and precompiles of `Ready`, an error-free validator call preserves state reads
and returns refusal or success. Success gives both the validator's decision and the
signatures behind it.

- `message_signed` gives `WeightedValidator.accepts` and `SignedMessage`. Every approval
  signs the same message digest, which includes the caller's installed hash.
- `op_signed` gives `WeightedValidator.acceptsOp` and `SignedOp`. Prior approvals sign the
  proposal and the last approval signs the final digest. In a batch the two Merkle proofs
  tie these digests to the signed roots, with the approvals in the remaining bytes.
  The final signature is checked even when its signer has already contributed weight.
- `message_signed_hypotheses` and `op_signed_hypotheses` exhibit error-free refusals
  on Fusaka with a zero threshold. All four declarations pin `propext`, `Classical.choice`
  and `Quot.sound`.

`WeightedSignatures/Spec.lean` defines `Signed` for the nonzero, positive-weight owner ID
of each parsed approval. A wallet signature recovers that address through ECRECOVER.
For a key the ID is the low 160 bits of the Keccak-256 of the signer bytes. The first
20 bytes name the verifier and the rest are the key.

`BytecodeLogic.VerifierCode` identifies the runtime in the validator's starting state,
including a possible EIP-7702 delegate. `WeightedSignatures/Verifiers.lean` applies
each verifier's `verify_sound` to the error-free child run behind `Accepting`.
For `P256KeyVerifier`, `accepts_canary` gives `accepts precompileValid` for the key,
digest and signature. For `CompositeKeyVerifier`, `CompositeSigned` gives its `accepts`
and a `MemberSigned` proof for every selected entry. There are exactly as many entries
as the threshold, with strictly increasing indices. On the composite digest, each
address signature recovers the member's nonzero address and each P-256 signature
satisfies the same P-256 relation. Other verifiers retain `Accepting` for the precise
call from the validator or composite.

The validator's decision supplies the complete parse and, for batches, both Merkle
proofs. `WeightedSignatures/Approvals.lean` proves that these fix the approvals, roots
and offsets uniquely. The signatures hold for every such parse. The two-byte length
fields bound each key, member and signature sent to a verifier. The project uses the
three checked runtimes by path and adds no bytecode.
