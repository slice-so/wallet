# Slice Wallet

Slice Wallet lets you approve transactions with passkeys or Ethereum wallets, limit what connected apps can spend, and choose guardians to help you recover access.

> [!WARNING]
> **Not yet suitable for production use.** The [leanSPHINCS signature scheme](https://github.com/ethereum/lean-sphincs#leansphincs) is still under audit and has not been finalized. Slice Wallet has not been externally audited. Do not use it to hold real funds.

We've conducted extensive [internal audits](./packages/contracts/README.md#audits--open-review) of the wallet. Our [formal proofs](#formal-verification) establish specific protections in the wallet contracts.

- **Owner approvals** — Owner signatures must meet the threshold you set. Each owner counts only once, even if they sign twice.
- **App permissions** — You can limit what an app can do and spend. With co-signing enabled, a session key alone cannot authorize a transaction.
- **Recovery** — A proposed owner change can take effect only once, after the waiting period and within the recovery window. Cancelling the proposal blocks it.

## Packages

- [`@slicekit/wallet`](./packages/wallet) — Low-level Slice Wallet runtime for Kernel v4 passkey accounts, isolated signing ceremonies, policy-scoped execution, provider integration, and recovery
- [`contracts`](./packages/contracts) — Solidity Kernel v4 modules, ERC-7913 key verifiers (P-256, leanSPHINCS, composite), revocation registry, ERC-8395 grant verifier, Foundry tests, and canonical deployment manifests
- [`formal`](./packages/formal) — Lean 4 proofs over the runtime bytecode of the weighted validator, P-256 and composite key verifiers, and authorization revocation registry

## Scope

Slice Wallet uses Kernel v4 smart accounts with weighted signers, including Ethereum wallets, passkeys, and post-quantum or composite ERC-7913 keys.

This repository owns the low-level wallet runtime, its onchain enforcement modules, and their formal proofs. Application identity, authentication, and the Wagmi connector live outside it.

- [Wallet SDK](./packages/wallet/REFERENCE.md) — entry points, provider, permissions, recovery, and relaying.
- [Contracts](./packages/contracts/README.md) — module architecture, key verifiers, security invariants, and deployments.
- [Formal proofs](./packages/formal/README.md) — Lean 4 theorems, assumptions, and verification commands.

## Application integration

Install `@slicekit/wallet` directly when building a wallet host, signer or recovery surface, custom EIP-1193/Viem integration, or wallet infrastructure.

## Development

```bash
bun install
bun run build
bun run type-check
bun run test

cd packages/contracts
forge soldeer install
forge build
forge test
```

For a quick check, run these scripts from the repository root with Foundry and Python 3. They compare the compiled runtime bytecode and deployment hashes with the values in the proofs.

```bash
packages/formal/composite_key_verifier/check-contract.sh
packages/formal/p256_key_verifier/check-contract.sh
packages/formal/authorization_revocation_registry/check-contract.sh
packages/formal/weighted_validator/check-contract.sh
```

## Formal verification

The proofs cover specific rules under the assumptions and limits linked below. They do not cover the leanSPHINCS signer or verifier.

- **Signing user operations and messages** — Approvals must reach the account's weight threshold. `WeightedValidator` counts each owner once, including P-256 and composite keys. [Lean 4](./packages/formal/README.md#weighted_signatures)
- **Owner and threshold changes** — Edits keep a live account's threshold between one and the total owner weight. [Lean 4](./packages/formal/README.md#weighted_validator) · [Certora](./packages/contracts/certora/README.md#weightedvalidator)
- **Recovery** — A pending owner rotation can execute at most once, with the proposed calls and nonce, after the delay and through expiry. [Halmos](./packages/contracts/test/symbolic/RecoveryKernel.t.sol)
- **App permissions and sessions** — Decoded calls must satisfy target, selector, value and argument rules. Cosigned sessions require both the session key and the co-signer to approve. Installed from the SDK's exact bytes on a Kernel account, an app permission never calls the account, delegates, changes its modules or upgrades it, and its transfers and fees stay within its limits. Certora ([calls](./packages/contracts/certora/README.md#scopedcallpolicy), [sessions](./packages/contracts/certora/README.md#cosignedsessionsigner)) · [Halmos](./packages/contracts/certora/README.md#app-permissions)
- **App grants** — The issuer must approve the full grant for the specified chain and verifier. The policy checks every audience and scope against the permission and enforces its time, request validity and delegation limits. Certora ([grants](./packages/contracts/certora/README.md#grantsignaturepolicy), [delegation](./packages/contracts/certora/README.md#delegationverifier))
- **Spending and gas budgets** — Recorded spending stays within each period's allowance. Gas charges count the operation's maximum cost against the lifetime or periodic limit. Certora ([spending](./packages/contracts/certora/README.md#spendinglimithook), [gas](./packages/contracts/certora/README.md#gaspolicy))
- **Sub-account parents** — `ParentExecutor` calls a sub-account only at its registered parent's request. [Certora](./packages/contracts/certora/README.md#parentexecutor)
- **Store keys** — Calls go outside the account and exclude multicall and role changes. Scoped keys require a selected store ID. `release` and `_addCurrencies` must target the store's registered address. [Certora](./packages/contracts/certora/README.md#slicerregistryhook)
- **Revocation** — With distinct storage slots, revocations require the issuer's call or signature and stay in force. Only the issuer can advance its epoch. [Lean 4](./packages/formal/README.md#authorization_revocation_registry)
- **Account creation** — `deploy` forwards the request and value to `KernelFactory`. `deployAndCall` sends the follow-up call only to the returned account. [Certora](./packages/contracts/certora/README.md#erc6492bootstrapfactory)
- **Kernel** — ZeroDev's Certora suite runs unchanged on the deployed Kernel build. [35 of 39 rules verify](./packages/contracts/certora/README.md#zerodev-kernel). Of the other four, one is the global `executeUserOp` invariant ZeroDev establishes one writer at a time and three check a fallback route that Slice accounts keep closed.
- **Specification strength** — The checks detect [128 of 137 sampled source mutations](./packages/contracts/certora/README.md#mutation-testing).

See the [Lean assumptions](./packages/formal/LIMITATIONS.md), [Certora bounds](./packages/contracts/certora/README.md) and [Halmos recovery setup](./packages/contracts/certora/README.md#recovery).

The runtime bytecode proofs require Lean via [elan](https://github.com/leanprover/elan), Foundry, Python 3, and the contract dependencies installed above. From the repository root, fetch the shared mathlib cache once and build all six projects.

```bash
(cd packages/formal/bytecode_logic && lake exe cache get)
packages/formal/check-all.sh
```

Run Certora and Halmos from the repository root. The Kernel count uses the last command for `CheckValidation`.

```bash
bun run contracts:certora
bun run contracts:symbolic
bun run contracts:certora:kernel
bun run contracts:certora:kernel --prover-inlining CheckValidation
```

## License

- `packages/wallet` (`@slicekit/wallet`): [MIT](./LICENSE-MIT) OR [Apache-2.0](./LICENSE-APACHE), at your option
- `packages/contracts`: [MIT](./packages/contracts/LICENSE)
- `packages/formal`: [MIT](./LICENSE-MIT) OR [Apache-2.0](./LICENSE-APACHE), at your option

A contribution is licensed as the package it changes. Third-party code keeps its own license notices.
