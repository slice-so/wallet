# `@slicekit/wallet`

Low-level TypeScript runtime for Slice Wallet: Kernel v4 smart accounts owned by weighted signers (passkey + leanSPHINCS composite keys, EOAs, or any ERC-7913 key), origin-isolated signing ceremonies, policy-scoped execution, a portable EIP-1193/EIP-5792 provider, multi-chain account syncing, and guardian recovery.

> [!WARNING]
> `@slicekit/wallet` is in beta and has not been audited. Do not use it in production or to secure funds you cannot afford to lose. Expect breaking changes before a stable release.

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
