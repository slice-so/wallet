# Wallet conformance specs

Run from the repository root with the local Certora Prover 8.22.0, Java 21 and Solidity 0.8.36. Use Halmos 0.3.3 for symbolic checks and `jq` for recovery and Kernel. The Kernel runner also needs `timeout` or `gtimeout` and the compiler pinned by the release manifest at `~/.svm/<version>/solc-<version>`.

```sh
bun run contracts:certora
bun run contracts:certora ScopedConditions
bun run contracts:symbolic
```

The first command runs all configurations in order. The second selects one by filename without the extension. The runner checks the version in `emv.jar` under `$CERTORA` (default `~/.local/share/certora/8.22.0`) and uses only that local jar. The third command runs the complementary Halmos checks in `packages/contracts/test/symbolic`.

All configurations use basic rule sanity checks and assume collision-free hashing with inputs up to 512 bytes. Explicit loop bounds apply to each loop, including copies and ABI encoding. Paths requiring more iterations are excluded. A rule about accepted calls states what must hold on success. It does not establish that every valid input succeeds.

## ScopedCallPolicy

`ScopedCallPolicy` uses one iteration for a plain permission, a single execution or a batch of at most one. The isolation probe selects a word from 0 through 127. The forbidden-key check installs one canonical plain entry and assumes distinct status and rule slots.

| Rule | Guarantee |
| --- | --- |
| `signatureRequiresLive` | Signature validation requires a live ID for the caller. |
| `operationRequiresLive` | Operation validation requires a live ID even for an empty batch. |
| `lifecycle` | Only the account can advance status from unused to live on install and from live to deprecated on removal. |
| `configurationIsolation` | Install and removal preserve the packed header and probed rule word for every other account and ID pair. |
| `callsAuthorized` | An accepted decoded call satisfies the independent target, selector and value checks for a plain permission. |
| `forbiddenKeys` | Installation accepts only a single-call key away from the account and cannot add a delegatecall or account key. |
| `conditionedCallsAuthorized` | An accepted decoded call matches the exact or wildcard key, stays within the cap and satisfies the condition at its byte offset. |
| `installedPermissions` | The named plain key reads back with zero cap and no conditions, and an absent alternative key stays absent. |
| `installedParameters` | Installation passes the expected account, ID, key and every encoded byte to the writer exactly once. |
| `storedParameters` | Writing preserves the length and every word on readback and leaves a distinct absent key empty. |

| Reinstallation rule | Guarantee | Mutation |
| --- | --- | --- |
| `unusedHasNoRules` | An unused ID has a clear header, including both packed selectors. Words 0 through 127 are zero at every rule key. | `reset-rule-status` |
| `firstInstallationOnly` | Install takes an unused ID to Live, even for an empty permission list. | `reopen-rules` |
| `retainedConfigurationBlocksInstall` | Removal takes a live ID to Deprecated. Every install at a Live or Deprecated ID reverts. | `reopen-rules`, `reset-rule-status` |

Install checks status before decoding permissions. One iteration bounds the permission list.

Both authorization rules start at the shared per-execution check. They do not check how the outer decoder forwards calls. Only `ScopedConditions` replaces the storage reader with a lookup for one account, ID and key. It returns an empty result elsewhere. Two iterations cover one condition with a symbolic offset and operands. EQUAL, GREATER_THAN, LESS_THAN, GREATER_THAN_OR_EQUAL, LESS_THAN_OR_EQUAL and NOT_EQUAL take one operand each. ONE_OF takes zero, one or two. The independent model checks membership by scanning the list and evaluates comparisons separately from the policy.

The three installation and storage configurations use two fixed 64-byte hashes for the rule slot, assuming the contract's concatenation of the same words. They check separate stages, leaving slot construction, multi-entry installation and an end-to-end conditioned install and call outside these rules.

- `ScopedPermissions` uses one iteration and one plain entry. Both sides share the 25-byte packed hash of call type, target and selector.
- `ScopedParameterInstallation` uses one iteration and records writer arguments for one value-only entry or one condition with one operand.
- `ScopedParameters` uses nine iterations to write and read arbitrary 96- or 288-byte strings at initially absent, distinct nonzero keys. The 320-byte two-operand encoding is outside this round trip.

Halmos checks three batch entries (`check_threeCalls`), nested bounds (`check_nestedOffset`, `check_nestedLength`), exact-key precedence (`check_specific`), duplicate keys (`check_duplicate`), combined conditions (`check_parameters`, `check_thirdCondition`) and empty or four-item membership (`check_membership`).

## SpendingLimitHook

`SpendingLimitHook` uses two iterations for up to two limits, two calls and two-word copies. Context binding uses one limit. Unused counters start clear. The harness reads transient storage and computes settlement independently. Neither configuration replaces external calls.

| Rule | Guarantee |
| --- | --- |
| `budget` | Listed limits have positive periods and spending within allowance, and unused entries have zero spending and window. |
| `uniqueTokens` | No two listed limits for a grant name the same token. |
| `configurationIsolation` | Install and removal preserve the list length and probed entry for other account and ID pairs. |
| `spendingIsolation` | Settlement preserves spending and windows for other account and ID pairs. |
| `currentPeriod` | Settlement adds the context charge or positive native balance loss to spending carried only from the same window. |
| `noOverlap` | An active check blocks another check, installation and removal on that account. |
| `bindsContext` | Starting a check binds its returned bytes and ID in the account's transient slot. |
| `consumesContext` | Settlement requires the saved ID and context and clears the slot. |
| `permitBudget` | A single Permit2 approval charges its full amount, excludes self and maximum allowance, and expires within the day. |
| `repeatedApprovals` | Two replacement approvals charge both amounts in full under the same restrictions. |

| Reinstallation rule | Guarantee | Mutation |
| --- | --- | --- |
| `retainedConfigurationBlocksInstall` | A nonempty list makes every install for the same account and ID revert. | `replace-list` |
| `freshConfiguration` | The list length, tokens, allowances and periods match the payload. Spending, windows and the account's active context start at zero. | `keep-counters` |

`freshConfiguration` uses `budget` for an arbitrary index inside or outside either list.

`SpendingApprovals` uses four iterations for the four argument words, one listed non-native token, a daily period, a 48-bit timestamp and zero native call value. The batch shares one spender and expiry. These rules check the returned context and leave token execution outside the model.

Halmos checks ERC-20 transfer and transferFrom charging (`check_transfer`), direct approvals (`check_approval`), combined transfers and grants (`check_batch`), mixed budgets (`check_mixed`) and successive windows (`check_sequence`, `check_adjacentWindows`).

## TimelockPolicy

This configuration uses the prover's default loop handling. The account supplies the signed operation. The EntryPoint getter returns an arbitrary current operation hash without changing storage. Enforcement of the returned time bounds and rollback outside the window belong to EntryPoint. The first delay read identifies the decoded ID. The fee rule uses the same decoder to inspect the paymaster prefix and validates from the original state.

| Rule | Guarantee |
| --- | --- |
| `epochMonotone` | The epoch increases by one when a configuration becomes installed and otherwise stays unchanged. |
| `proposalLifecycle` | A proposal moves from unused to pending to executed or cancelled and keeps its original window and epoch. |
| `cancellationAuthority` | Only the account or its enabled guardian can cancel a pending proposal. |
| `creationWindow` | A new pending proposal uses the installed epoch, delay from creation and expiration period. |
| `executionWindow` | Execution consumes the account's pending proposal in the current epoch and returns both stored time bounds. |
| `configIsolation` | Install and removal preserve other account and ID configurations. |
| `proposalIsolation` | Creation, cancellation and validation preserve proposals for other account and ID pairs. |
| `noAccountCharge` | Validation fails for a nonzero maximum fee with short paymaster data or a zero paymaster address. |

| `TimelockReinstall` rule | Guarantee | Mutation |
| --- | --- | --- |
| `retainedState` | An inactive policy has zero guardian and EntryPoint override. Proposal and commitment epochs are at most the current epoch. | `keep-guardian`, `erase-epoch` |
| `retainedConfigurationBlocksInstall` | A nonzero delay makes every replacement install revert. | `replace-timelock` |
| `freshConfiguration` | Install sets the supplied delay, duration and guardian, selects the default or explicit EntryPoint and advances the epoch by one. Earlier proposals and commitments have lower epochs. | `keep-guardian`, `erase-epoch` |

After reinstall, old proposal keys stay occupied and pending proposals remain cancellable. Execution and consumption of same-transaction commitments require the current epoch.

Halmos checks commitment binding (`check_commitment`, `check_commitmentEpoch`), timestamp boundaries (`check_boundaries`), sponsored creation (`check_sponsoredCreation`) and malformed creation requests (`check_malformedCreation`).

## WeightedSigner

Three iterations cover up to three members or approvals. Domain hashes are arbitrary functions of input and mode. Recovery and external verification return an arbitrary signer per digest and approval position, with zero for failure. The first total-weight read identifies the configured ID. Approval order applies to signatures, independently of storage order. The rules leave digest construction and signature verification outside the quorum model.

| Rule | Guarantee |
| --- | --- |
| `messageQuorum` | Listed signers in strictly increasing order meet the positive message threshold. |
| `operationQuorum` | Listed signers meet the positive threshold with increasing proposal signers and each weight counted once, including the final signer. |
| `recordsAgree` | Reachable records agree with total weight, threshold, list termination and the single-member representation. |
| `signerIsolation` | Validation preserves signer state, and install and removal preserve unrelated configurations and records. |
| `freshConfiguration` | Removal clears weight, configuration hash and signer records, and reinstalling different data changes the hash. |

| `WeightedSignerReinstall` rule | Guarantee | Mutation |
| --- | --- | --- |
| `retainedConfigurationBlocksInstall` | A nonzero total weight makes every replacement install revert. | `replace-signers` |
| `installedSigners` | The payload determines the head, links, weights, total, threshold, single-signer flag and configuration hash. Omitted signers have zero weight and link. | `keep-signer` |

`installedSigners` uses `recordsAgree` for an arbitrary signer and up to three members. A single signer occupies only the header. The hash covers the payload after the ID. Identical bytes restore the same hash. A new salt changes it.

Halmos checks proposal and final digest binding (`check_proposal`, `check_final`), wallet recovery (`check_wallet`), verifier handling (`check_verifier`, `check_badVerifier`), malformed approvals (`check_malformed`) and stateless validation (`check_stateless`).

## WeightedValidator

Three iterations cover one, two or three owners, including removal at the head, middle and tail. The canonical install payloads are 256, 320 and 384 bytes. The contract allows 256 owners. Only the list invariant bounds addition to a starting count below three for the account being changed. For removal and reweighting it uses the same invariant for the targeted owner as for the arbitrary address being checked. The threshold invariant has no count assumption.

| Rule                                 | Guarantee                                                                                                                                                                                                   | Mutation                |
| ------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------- |
| `ownerIsolation`                     | Each writer preserves every other account's header, owner records, removal marks and both hashes. User operation validation preserves them for every account.                                               | `wrong-account`         |
| `thresholdBounds`                    | An empty root has zero threshold. A live root has a positive threshold at most its total weight.                                                                                                            | `unreachable-threshold` |
| `recordsAgree`                       | The account terminates a list of distinct, live, nonzero owners. Its length and weight sum match storage. Every unlisted address has zero weight and no link.                                               | `truncate-list`         |
| `installedOwners`                    | From a cleared record, `onInstall` assigns only the supplied weight for that address, respects permanent removals, sets the supplied threshold and initializes both hashes to the payload hash.             | `first-weight`          |
| `explicitChanges`                    | `addOwner` enables an unused ID, `removeOwner` clears and marks a live ID, and `setWeight` changes a live ID. Other weights and marks stay put. Only `setThreshold` changes the threshold between installs. | `forget-removal`        |
| `hashTransitions`                    | Every edit advances `configurationHash`. Only a weight increase or any threshold assignment, even the same value, advances `installHash`. Each advance hashes the previous value with the call hash.        | `skip-weight-rekey`     |
| `uninstallClears`                    | With a consistent list, funded call, uint64 byte length and sufficient gas, removal clears the header, links, weights and hashes. Removal marks persist. An empty root stays empty.                         | `leave-owner`           |
| `freshConfiguration`                 | After successful uninstall and reinstall, the replacement alone supplies weights and threshold. The original install hash returns exactly when the two accepted payloads are byte-identical.                | `ignore-salt`           |
| `retainedConfigurationBlocksInstall` | A nonzero total weight makes `onInstall` revert for every payload.                                                                                                                                          | `overwrite-installed`   |

The harness independently reads install arrays and hashes canonical edit calls. Freshness follows from the initial payload length differing from a 64-byte update and each later update starting with a different parent hash. The hash rule checks the exact update even without that history. Callers must choose a fresh salt to distinguish otherwise identical installs. The validator binds approvals to `installHash` and uses current membership and weights. Adding or removing an owner and lowering or retaining a weight leave that hash intact.

Recovery calls `onUninstall` then `onInstall` directly. Kernel can also revoke a validator and ignore a failed cleanup callback. A revert leaves the old validator storage intact, so the next install is blocked until cleanup succeeds. The rule starts from that retained state. It does not model gas exhaustion, Kernel registration or execution of the recovery batch.

Validation uses abstract domain hashes and recovered signers. Halmos checks approval reuse and binding (`check_reinstall`, `check_rekey`, `check_staleProposal`, `check_removed`), rejected and padded installs (`check_install`), the cap (`check_cap`), three-owner links and quorum (`check_unlink`, `check_threeOwners`), edit sequences (`check_sequence`) and cross-account changes (`check_isolation`, `check_otherChanges`).

The patches in `mutants/WeightedValidator/` use paths relative to `packages/contracts`. Apply one at a time in a temporary copy with `patch -p1`, then run `bash scripts/certora.sh WeightedValidator --rule <rule>` there.

## CosignedSessionSigner

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `installedPermission` | Every live ID has its low 28 bytes clear and a nonzero co-signer. | `unreachable-id` |
| `successfulValidation` | A caller can validate its own operation with a 237-byte signature. | `refuse-all` |
| `bothApprovals` | Success requires the installed ERC-7913 key's approval and low-s recovery of the installed co-signer. Validation data equals the signed deadline shifted by 160 bits. | `skip-session`, `wrong-operation` |
| `malformedRefused` | A short frame, signer length outside `[21, signature.length − 89]` or zero deadline returns 1 without reverting. | `unchecked-length` |
| `refusesMessages` | Every ERC-1271 check returns `0xffffffff`. | `enable-messages` |
| `signerIsolation` | Install and uninstall preserve other account and ID pairs and other accounts' installation counts. | `wrong-account` |
| `freshConfiguration` | Uninstall clears both keys and the live bit. Reinstall uses both replacement keys. | `retain-key` |
| `retainedConfigurationBlocksInstall` | A live record left by a reverted callback blocks reinstall until cleanup succeeds. | `overwrite-live` |

- Kernel passes `bytes32(bytes4 permissionId)` and can ignore a reverted uninstall. State rules use `installedPermission`. Installing identical keys restores the same signing authority.
- The caller selects the configuration independently of the operation sender. The proposal binds operation sender, ID, call-data hash, nonce, uint48 deadline and uint128 fee cap. The co-signer binds the operation hash and deadline.
- The harness aligns the EIP-712 envelope as 32 + 32 + 2 bytes. ERC-7913 uses an arbitrary result per verifier, selector and argument hash. ECRECOVER is uninterpreted.
- Three iterations cover an 84-byte signer (20-byte verifier plus 64-byte key). Sixteen copy iterations cover 512 bytes. The witness adds a 64-byte proof, two-byte length and 87-byte tail, with empty deployment and paymaster data. Default partial-word hashing preserves this witness. Enabling `-hashing_maskOddBytes` excludes it.
- The malformed-frame check bounds pre-verification gas and max fee per gas to 120 bits for safe cost arithmetic. The verifier checks the variable proof format.

## GrantSignaturePolicy

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `installedGrantDomain` | Each live account and ID has one domain with the grant name, version and verifier address. | `wrong-domain` |
| `authorizedGrant` | Success requires a canonical slot, approved entries for the caller and ID, installed time, request and delegation bounds and the matching digest. Validation data carries the permission expiry. | `unbounded-duration` |
| `audienceScopesBound` | An approved list contains at least one audience, permits every audience and scope and returns their ordered hash. | `unlisted-scope` |
| `configurationIsolation` | Install and uninstall preserve every other account and ID pair's configuration, domain, limits and memberships. | `shared-scopes` |
| `installedLimits` | Installation uses a fresh ID and sets the supplied flags, limits and memberships for an arbitrary previously absent value. | `wildcard-scopes` |
| `retirement` | Uninstall clears expiry, domain count and limits, retires the ID and retains membership bits. | `keep-limits` |
| `retiredIdBlocksInstall` | Every install at a retired ID reverts. Renewal uses a fresh ID. | `reuse-retired` |

- `GrantSignaturePolicyScopes` checks the private parser through Certora's wrapper. `GrantSignaturePolicy` checks its caller, ID, entries, decision and returned hash against the fixed grant encoding.
- Six entry words in a 672-byte slot cover two audiences with one scope each, three sign-in audiences or four scopes on one audience. Four iterations also bound each installation list. Thirteen copy iterations cover the grant words.
- State rules use `installedGrantDomain` over `domains[0][id][account]`. Compilation without IR preserves `0x1901`, the separator and the nested hash as separate inputs to the final Keccak. The nested hash is an arbitrary function of account, type, grant hash and replay mode.
- A zero session cap leaves the permission expiry in force. The installed request cap is positive. Grant request duration may be zero. Empty scopes permit sign-in.

## DelegationVerifier

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `audienceFields` | Each audience hash binds its name and ordered scopes. The array hash preserves audience order. | `repeat-first-scope` |
| `grantFields` | The struct hash matches the CVL model of the delegation type and all 12 fields, including required components and parent hash. | `drop-parent` |
| `grantDigest` | The domain binds name, version, chain and verifier. The proof message is `B = 0x1901 ‖ domainSeparator ‖ hashGrantStruct`. The Ethereum digest is `keccak256(B)`. | `wrong-prefix` |
| `ethereumGrant` | A plain proof binds the issuer to its chain and address. The nonzero issuer approves via ERC-1271 with code or 65-byte low-s ECDSA with v ∈ {27, 28} otherwise. | `skip-wallet`, `wrong-eoa-digest` |
| `p256Grant` | Acceptance binds both coordinates to the modeled JWK thumbprint and requires P-256 approval of SHA-256(B) with a 64-byte proof. | `sign-keccak`, `wrong-thumbprint` |
| `wrappedRequest` | The simulated ERC-1271 approval uses the bound issuer, Ethereum grant digest and decoded inner proof. | `wrong-wrapped-digest` |
| `wrappedGrant` | A successful counterfactual check requires ERC-1271 approval of the supplied digest and inner proof. | `trust-factory` |
| `simulationReverts` | Simulation always reverts, rolling back preparation. | `commit-preparation` |
| `selfOnly` | Both helpers reject outside callers. | `public-check` |

- `DelegationVerifierAudiences` checks the array loop against CVL. `DelegationVerifierFields` checks the full length of the grant's sole immutable audience array and the position of its arbitrary returned hash. IR compilation exposes the fixed 416-byte struct encoding.
- Two iterations cover empty, singleton and ordered pair encodings for audiences, scopes and required components. The 96-byte variable hash bound covers the issuer URN and two element hashes.
- `DelegationVerifier` uses one calldata grant per rule and an arbitrary struct digest shared across calls. Precomputed type, name and version hashes match Solidity constants. The harness aligns the SHA-256 input as 2 + 32 + 32 bytes. A separate hook checks the 66-byte call to precompile 2 because the prover can model both packed hashes with the same function.
- String formatting and Base64 use deterministic tags. The rules check chain, address, coordinate order and URL-safe unpadded mode. ECRECOVER and the P-256 backend are uninterpreted. The P-256 profile accepts high s. ERC-1271 decisions can change after factory preparation.
- Sixteen copy iterations cover a 512-byte ERC-6492 wrapper. The 192-byte hash bound covers the 160-byte domain, issuer text and a 65-byte inner proof. The ERC-6492 witness records an inner approval through rollback. The outer return value depends on a 36-byte revert payload whose packed and decoded hashes the prover treats differently. Halmos covers end-to-end deployment and rollback (`check_counterfactual`) and factory errors (`check_factory`).
- Callers enforce grant validity, ancestry, attenuation, revocation and HTTP authorization.

For these three contracts, apply each patch in a temporary copy of `packages/contracts` with `patch -p1 < certora/mutants/<Contract>/<mutation>.patch`. Run `bash scripts/certora.sh <configuration> --rule <rule>` there.

## ParentExecutor

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `parentAuthority` | Each outgoing call targets the named account and requires its stored nonzero parent as caller. | `open-unlinked` |
| `linkIsolation` | Install and removal preserve every other account's link. Execution preserves all links. | `wrong-account` |
| `installedLink` | Install requires an empty link, a nonzero parent distinct from the caller and the current generation. It sets that parent and preserves the generation. | `stale-generation` |
| `removedLink` | Removal requires and clears a parent. The generation becomes `uint96(uint256(keccak256(abi.encode(chainId, account, generation))))`. | `omit-chain` |

A persistent CALL hook records attempts across reverts. The authority rule uses a nonzero caller. Isolation covers direct writes with `HAVOC_ECF` for the account call. Three iterations bound copies and return decoding. CVL computes the removal hash.

## DomainSignaturePolicy

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `domainBounds` | Each live ID has 1–8 domains and a clear retirement flag. Inactive IDs have zero domains. | `ninth-domain` |
| `refusesOperations` | Every operation check returns 1. | `allow-operations` |
| `authorizedMessage` | Success requires a live ID, a canonical slot, an index below the count and the nested digest in that stored domain on this chain. It returns `validUntil << 160`. | `ignore-chain`, `past-end` |
| `configurationIsolation` | Install and removal preserve every other pair's configuration and domains. Operation checks preserve all pairs. | `shared-domain` |
| `retirement` | Removal requires a live ID, clears its expiry, count and listed domains and marks it retired. | `forget-retirement` |
| `retiredIdBlocksInstall` | Every install at a retired ID reverts. | `reuse-retired` |

Nine iterations cover the eight-domain limit and a ninth entry. CVL rebuilds the separator. The harness matches the policy's 2-, 32- and 32-byte writes for the EIP-712 hash. The nested hash is an arbitrary function of caller, type, contents and replay mode. Kernel enforces expiry.

## GasPolicy

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `budget` | Spending stays within allowance. Unused IDs and lifetime budgets keep both periodic counters at zero. | `over-budget` |
| `refusesMessages` | Signature checks return 1 or revert. | `allow-messages` |
| `lifecycle` | Install requires NA and sets Live. Removal requires Live and sets Deprecated. The window stays the same or advances. | `reinstall` |
| `configurationIsolation` | Install, removal and validation preserve status and all six budget fields for every other account and ID pair. | `wrong-budget` |
| `checkEffects` | Success requires Live. Checks preserve status and terms. Failures and optional sponsorship preserve all counters. | `charge-failure` |
| `paymasterRequired` | Success requires a nonzero payer for supplied or required sponsorship and a match for any enforced address. | `ignore-pin` |
| `lifetimeCharge` | A charged operation fits the remaining allowance and deducts its maximum cost exactly. | `omit-preverification` |
| `periodicCharge` | Charged operations use the window in nonce bytes 6–11. The window stays the same or advances. Spending carries only in the same window and increases by the maximum cost. Validation returns the exact bounds. | `late-start`, `rollback-window` |

CVL multiplies the sum of pre-verification gas, both account limits and both paymaster limits by the maximum fee per gas. Only required sponsorship counts against the budget. The harness reads the 52-byte paymaster prefix.

For charged window `w` and period `p`, EntryPoint enforces `validAfter = max(w * p - 1, 0)` and `validUntil = (w + 1) * p - 1`, with `0 < validUntil < 2^47`.

For these three modules, apply `patch -p1 < certora/mutants/<Contract>/<mutation>.patch` in a temporary copy of `packages/contracts`, then run `bash scripts/certora.sh <Contract> --rule <rule>`.

## SlicerRegistryHook

`SlicerRegistryHook` covers arbitrary sequences of installs, updates and removals, with up to two entries per install, add and remove list. `SlicerRegistryCalls` checks `executionsAuthorized` from `preCheck` for single calls and batches of one or two calls. The harness reads the outer frame independently and shares Solady's batch decoder with the hook.

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `selectionCount` | Each permission's count equals the number of selected store IDs, including after removal and re-addition in one update. | `forget-removals` |
| `installationCount` | Each account's installation count equals its number of live permissions. | `wrong-account` |
| `accountIsolation` | Every entry point preserves other accounts' installation counts, live bits, selection counts and memberships. | `wrong-account` |
| `scopePersists` | A scoped permission keeps a nonempty selection through updates and removal. A retired permission stays inactive. | `allow-empty`, `reuse-scoped` |
| `uninstallClears` | Successful removal clears the caller's live bit and retains the selection count. | `wrong-account` |
| `retiredIdBlocksInstall` | Installation at a retired scoped ID reverts for every payload. | `reuse-scoped` |
| `executionsAuthorized` | An accepted execution uses a live permission and single or nonempty batch mode with default or try execution and zero remaining mode bytes. Each call goes outside the account and excludes multicall and role changes. | `first-call-only`, `accept-trailing-word`, `trust-registration` |

For `_addCurrencies` and `release`, the target answers `slicerId()` and SliceCore answers `slicers(id)` with exactly one word each. The low 160 bits of the registry answer equal the target. Each read has independent success, length and word. Scoped permissions require a selected ID from the target for these calls and from the full first argument for other calls. Only unrestricted permissions accept data shorter than four bytes, `slice` or `batchWithdraw`.

Halmos checks canonical and missing stores (`check_canonical`, `check_missingStore`), mixed batches (`check_batch`, `check_forbiddenBatch`, `check_dynamicBatch`, `check_nonCanonicalBatch`), selection changes and retirement (`check_update`, `check_resize`, `check_atomicUpdate`, `check_uninstall`).

## Erc6492BootstrapFactory

Two iterations cover up to two re-encoded packages. KernelFactory and a symbolic account each supply an arbitrary status, 64-bit return length and first word. A symbolic index checks every byte sent to these endpoints, including on failure. The call trace retains destinations, values, sizes and status for other returned addresses.

| Rule | Guarantee | Mutation |
| --- | --- | --- |
| `noAuthority` | Plain calls preserve the factory's storage. Only the deployment methods call KernelFactory, and only preparation can then call the account it returns. Only the fallback can delegate, to itself. | `cache-account` |
| `forwardsDeployment` | `deploy` forwards the complete original request and value once, preserving offsets, padding and trailing bytes. It returns the address KernelFactory supplies and reverts on failure. | `drop-value` |
| `preparesAccount` | `deployAndCall` deploys the supplied packages and nonce, calls the returned account once with the supplied bytes and returns that account. Both calls carry zero value and either failure reverts. | `change-selector`, `next-nonce`, `ignore-failure` |

Compressed calls stay with the Halmos vectors (`check_compressed`, `check_vectors`). Halmos also checks value rejection (`check_rejectValue`) and exact revert bytes (`check_deploy`, `check_deployAndCall`).

For both contracts, apply `patch -p1 < certora/mutants/<Contract>/<mutation>.patch` in a temporary copy of `packages/contracts`, then run `bash scripts/certora.sh <configuration> --rule <rule>`.

## Recovery

`test/symbolic/RecoveryKernel.t.sol` checks how the recovery permission composes on the released Kernel implementation (`deployments/kernel-v0.4.0.json`) behind an ERC-1967 proxy. Every operation runs through Kernel's `validateUserOp` and execution. A stand-in EntryPoint applies EntryPoint v0.9's timestamp window, valid after `validAfter` and through `validUntil`, and refuses a failed signature or policy check. It skips nonce sequencing, so a replayed operation reaches the policies, and reverts a refused or failed operation whole. Every check expects each execution it allows to succeed. The Forge test `testRecoveryAtEntryPoint` runs the same signed operations through the canonical EntryPoint and factory, at both window boundaries.

The account starts on chain 8453 with one root owner, weight 1, threshold 1. Its recovery permission allows only `onUninstall` and `onInstall` on the root validator and `createProposal` on the timelock. It has a timelock with a 10-second delay, a 20-second window and a cancelling guardian, and a two-of-two guardian signer. The guardians' ERC-7913 verifier accepts a proof the test computes, so every signed operation carries both approvals and only the policies and Kernel decide. Operations charge no fees and carry no paymaster or `initCode`. Proposals start at time 100 and attempts run at 111 unless a check makes them symbolic. The rotation batch is `[onUninstall(""), onInstall(config)]`. Five iterations bound each loop. Halmos takes keccak as collision-free, and `check_calls` states that for a concrete preimage over 128 bytes, which Halmos leaves without that axiom.

| Check | Guarantee | Mutation |
| --- | --- | --- |
| `check_batch` | Only the proposed calldata at the proposed nonce executes. Another one-owner rotation, with symbolic owner addresses, salts and nonce sequence, is refused, and the proposal still executes. | `ignore-batch` |
| `check_calls` | Reversed calls, the uninstall alone or the uninstall with symbolic data is refused. | `ignore-batch` |
| `check_scope` | A proposal executes only for the account and permission that proposed it, even when it names another account's or permission's exact nonce. | `ignore-account`, `ignore-id` |
| `check_window` | With symbolic creation time, delay, window and attempt time, the proposal executes exactly after its delay and within its window, and otherwise stays pending. Creation time, delay and window are nonzero, the window closes before 2^47, and the attempt is a 48-bit time from creation on. | `drop-delay`, `drop-expiry` |
| `check_cancel` | A proposal cancelled by the account or the guardian, at any time from creation, never executes at any later time below 2^47 − 30. A new proposal for the same batch does. | `accept-cancelled` |
| `check_once` | An executed proposal, executed at any time in its window, is refused at every later time. | `accept-executed` |
| `check_reinstall` | Reinstalling the timelock with any nonzero 32-bit delay voids pending proposals. | `ignore-epoch` |
| `check_replace` | Removing the permission retires its ID with its pending proposals. A proposal that named the next ID's nonce doesn't carry over to it. | `ignore-id` |
| `check_owners` | After execution, the root holds exactly the batch's two distinct symbolic owners, nonzero weights and threshold, in list order, and every other address has no weight. | `retain-owner` |

Each `check_` has a `reach_` counterpart that runs it and then fails. Halmos must report a counterexample for every one: `reach_batch`, `reach_calls`, `reach_scope`, `reach_windowDue`, `reach_windowEarly`, `reach_windowLate`, `reach_cancel`, `reach_once`, `reach_reinstall`, `reach_replace` and `reach_owners`.

```sh
bun run contracts:symbolic --match-contract RecoveryKernelSymbolic
bun run contracts:symbolic --match-contract RecoveryKernelSymbolic --function reach_
```

The patches in `test/symbolic/mutants/<Contract>/` use paths relative to `packages/contracts`. In a temporary copy of `packages/contracts`, apply one with `patch -p1 < test/symbolic/mutants/<Contract>/<mutation>.patch` and run `bash scripts/halmos.sh --match-contract RecoveryKernelSymbolic --function <check>`. It must report a counterexample.

## App permissions

`test/symbolic/AppPermissionKernel.t.sol` checks app permissions on the released Kernel implementation (`deployments/kernel-v0.4.0.json`) behind an ERC-1967 proxy, installed with the exact bytes `@slicekit/wallet` encodes. `test/fixtures/appPermissions.json` holds the SDK's install calls for four permissions: an ERC-20 transfer, a native transfer, a Permit2 allowance and a co-signed checkout session. An SDK test regenerates the file and fails when the encoding changes. Each check installs one permission through a call from the account, with every module at its address in `deployments/addresses.json`. Every operation runs through Kernel's `validateUserOp` and execution. A stand-in EntryPoint applies EntryPoint v0.9's timestamp window and reverts an operation whose signature or policy check fails. An operation whose execution fails keeps validation's charges, as in `handleOps`. The stand-in skips nonce sequencing, prefunding and fee settlement. Every operation leaves the account's storage, including its modules, root and implementation slot, and the root validator's storage unchanged. The Forge test `testSdkPermissionsMatchApproval` reads back each installed configuration, and `testSdkOperationsAtEntryPoint` runs each permission's operation through the canonical EntryPoint with a real ECDSA co-signature.

The account starts on chain 8453 with one root owner. Each permission's session key is an ERC-7913 key whose verifier accepts a proof the test computes, so its approvals stand for any signed operation. The checkout co-signer is the ECDSA address the SDK installs. Halmos leaves ECRECOVER uninterpreted, so each key's co-signature is derived from the key and digest and recovers to that key's address on every path. The permissions are valid for an hour from time 1,800,000,000. The transfer permission allows 100 tokens a day and the native permission 0.01 ETH a day. Both pay their own fees from a weekly budget of 410,000,000,000,000 wei, and their operations ask for 2^22 gas in all, a power of two that keeps the overflow-checked fee multiplication within Halmos's reach. A paymaster sponsors the Permit2 permission, which allows 200 tokens a week and 10 operations a minute. Eight iterations bound each loop. Halmos takes keccak as collision-free. Halmos 0.3.3 can't decode a storage key whose preimage includes the hash of empty bytes, and Kernel derives its transient keys from the UserOp hash, so the hash enters as a fresh word constrained equal to it.

| Check | Guarantee | Mutation |
| --- | --- | --- |
| `check_integrity` | Under each of the four permissions, an operation is refused when it calls the account with any selector, alone or after an allowed call, delegates in either execution mode, or rotates the root validator's owners. Installing or removing a module, replacing the root validator or upgrading to any implementation is refused both through `execute` and as the operation's own call data, as is any other selector, alone or after `executeUserOp`. Under the three permissions with a hook, the allowed call with any amount is refused without `executeUserOp`, which runs the hook. The permission's allowed call still executes afterwards. | `allow-self-approval`, `allow-delegate` |
| `check_cosigning` | A checkout operation with any amount executes only with both the session key's approval of its proposal and the installed co-signer's signature of the operation hash. An invalid session proof or another key's co-signature is refused and leaves the allowance unchanged. | `omit-session`, `omit-cosigner` |
| `check_limits` | Under the three permissions with spending limits, after a first operation moves one unit, a second operation with any 64-bit amount and any maximum fee per gas below 2^120 executes exactly when the total fits the allowance and, for the two that pay their own fees, both operations' maximum gas cost fits the weekly budget. Over the budget it is refused. Over the allowance it reverts in the hook and keeps its gas charge. Recorded spending equals the amounts charged and stays within the allowance. The recorded gas equals the charged maximum costs and stays within the budget. | `ignore-spent`, `ignore-gas-spent` |

Each `check_` has a `reach_` counterpart that runs it and then fails. Halmos must report a counterexample for every one: `reach_integrity` for each permission and each shape that applies to it, `reach_cosigning` for each combination of approvals, and `reach_limits` for each permission with a second operation of 99 units, at the largest fee per gas the weekly budget allows where the account pays.

The mutations patch Slice's modules. Kernel's own refusals come from its released bytecode.

```sh
bun run contracts:symbolic --match-contract AppPermissionKernelSymbolic
bun run contracts:symbolic --match-contract AppPermissionKernelSymbolic --function reach_
```

Apply each patch in `test/symbolic/mutants/AppPermissionKernel/` as for Recovery and run `bash scripts/halmos.sh --match-contract AppPermissionKernelSymbolic --function <check>`. It must report a counterexample.

## Mutation testing

The checks detected **128 of 137 sampled source mutations**. A mutation counts as detected when Halmos reports a counterexample for a `check_` or a non-sanity Certora rule fails. Certora detected three of the 128 after Halmos reached its time limit.

Gambit 1.0.6 sampled at most ten mutations per contract with seed 42. Halmos 0.3.3 and Certora Prover 8.22.0 each had a two-hour bound per run.

| Undetected mutations | Effect |
| --- | --- |
| `AuthorizationRevocationRegistry` 7, `SlicerRegistryHook` 7 | Both preserve behaviour. The salt defaults to zero and a later check enforces the same calldata offset bound. |
| `ParentExecutor` 4, 5, 8 and `DomainSignaturePolicy` 5, 9 | These five change only event emission, which is outside the specified properties. |
| `SpendingLimitHook` 2, `DelegationVerifier` 9 | Both remove a loop increment. Installing limits for two distinct tokens or hashing a nonempty list of required components runs out of gas and reverts, granting no new authorization. |

Every `check_` without a mutation counterexample has a `reach_` witness that runs the check and then fails. Halmos must report a counterexample for each witness.

```sh
bun run contracts:symbolic --match-contract DenySignaturePolicySymbolic --function reach_
```

## ZeroDev Kernel

ZeroDev's eight Certora configurations run unchanged on the Kernel commit pinned in `deployments/addresses.json`, with the compiler settings from `deployments/kernel-v0.4.0.json`. The table uses the release run for seven configurations and `--prover-inlining` for `CheckValidation`.

```sh
bun run contracts:certora:kernel
bun run contracts:certora:kernel --prover-inlining CheckValidation
```

| Configuration | Verified |
| --- | ---: |
| `CheckValidation` | 11/14 |
| `Kernel` | 3/4 |
| `ModuleWriters` | 4/4 |
| `Permission` | 3/3 |
| `PermissionEquivalence` | 2/2 |
| `PhaseCWriterLocal` | 8/8 |
| `SetRootLifo` | 2/2 |
| `SystemComposition` | 2/2 |

Certora verifies 35 of the 39 rules on the deployed Kernel build. The other four are one global invariant and three fallback routing checks.

- `Kernel` — The fourth rule is the global invariant `nonRootCannotBypassFastPathWithExecuteUserOp`. ZeroDev's own Certora runs also leave it unproved in that form. ZeroDev establishes it by identifying all four writers in the source and verifying that each preserves it. All four `PhaseCWriterLocal` rules and their four reachability checks verify.
- `CheckValidation` — Two unnamed parameters prevent Certora from applying the `_validateUserOpFallback` summary on this optimized via-IR build. `routeRootZeroRoutesFallback` remains unproved, `sanityFallbackRouteReachable` has no witness and `fallbackRoutedOnlyWhenRootZero` holds only vacuously. On Slice accounts, `KernelUUPS` keeps the fallback route closed. `_fallbackValidatorAvailable()` returns `false`, so `_setRoot` requires a nonzero root.
