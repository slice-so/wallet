# Wallet conformance specs

Run from `packages/contracts` with the local Certora Prover 8.22.0, Java 21 and Solidity 0.8.36.

```sh
bun run test:wallet:certora
bun run test:wallet:certora ScopedConditions
bun run test:wallet:symbolic
```

The first command runs all configurations in order. The second selects one by filename without the extension. The runner checks the version in `emv.jar` under `$CERTORA` (default `~/.local/share/certora/8.22.0`) and uses only that local jar. The third command runs the complementary Halmos checks in `wallet/test/symbolic`.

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

The patches in `mutants/WeightedValidator/` use paths relative to the wallet directory. Apply one at a time in a temporary copy with `patch -p1`, then run `bash ../scripts/certora.sh WeightedValidator --rule <rule>` there.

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
bun run test:wallet:symbolic --match-contract RecoveryKernelSymbolic
bun run test:wallet:symbolic --match-contract RecoveryKernelSymbolic --function reach_
```

The patches in `test/symbolic/mutants/<Contract>/` use paths relative to the wallet directory. In a temporary copy of `packages/contracts`, apply one from its wallet directory with `patch -p1 < test/symbolic/mutants/<Contract>/<mutation>.patch` and run `bash ../scripts/halmos.sh --match-contract RecoveryKernelSymbolic --function <check>`. It must report a counterexample.
