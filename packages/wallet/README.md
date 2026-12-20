# `@slicekit/wallet`

Low-level TypeScript runtime for Slice Wallet: Kernel v4 smart accounts owned by weighted signers (passkey + leanSPHINCS composite keys, EOAs, or any ERC-7913 key), origin-isolated signing ceremonies, policy-scoped execution, a portable EIP-1193/EIP-5792 provider, multi-chain account syncing, and guardian recovery.

> [!WARNING]
> **Not yet suitable for production use.** The [leanSPHINCS signature scheme](https://github.com/ethereum/lean-sphincs#leansphincs) is still under audit and has not been finalized. Slice Wallet has not been externally audited.
>
> `@slicekit/wallet` is in beta. Do not use it to hold real funds. Expect breaking changes before a stable release.

We've conducted extensive [internal audits](https://github.com/slice-so/wallet/blob/main/packages/contracts/README.md#audits--open-review) of the wallet. See what our [formal proofs](https://github.com/slice-so/wallet#formal-verification) establish about owner approvals, app permissions and recovery.

## Installation

```bash
npm install @slicekit/wallet viem
```

## Quick start

```ts
import { createSliceWalletProvider } from "@slicekit/wallet/provider"
import type { Address } from "viem"
import { createWalletClient, custom } from "viem"
import { base } from "viem/chains"

const provider = createSliceWalletProvider({ chainIds: [base.id] })
const [account] = (await provider.request({
  method: "eth_requestAccounts"
})) as [Address]
const _client = createWalletClient({
  account,
  chain: base,
  transport: custom(provider)
})
```

## Documentation

- [Reference](https://github.com/slice-so/wallet/blob/main/packages/wallet/REFERENCE.md):
  entry points, the provider, app permissions, recovery, account changes and
  relaying.
- [Slice ID wallet docs](https://docs.slice.so/id/wallet): the wallet as Slice
  ID's apps use it.

## License

[MIT](./LICENSE-MIT) OR [Apache-2.0](./LICENSE-APACHE), at your option. The prebuilt `lean-sphincs/signer.wasm` is Symbolic Software's `leansphincs-rs` with RustCrypto's `zeroize`, under their [MIT license](./lean-sphincs/LICENSE-MIT).
