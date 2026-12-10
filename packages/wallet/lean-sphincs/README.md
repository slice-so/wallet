# leanSPHINCS Signer (`signer.wasm`)

WebAssembly wrapper around Symbolic Software's unmodified [`leansphincs-rs`](https://github.com/symbolicsoft/leansphincs-rs) crate (pinned in [`Cargo.toml`](./Cargo.toml)), with its Standard profile, behind the minimal C ABI in [`src/lib.rs`](./src/lib.rs).

- **Runtime:** Loaded by `createSliceWalletLeanSphincsSigner` (`../src/protocol/leanSphincsSigner.ts`) and exposed through `leanSphincs` (`@slicekit/wallet/utils`). Each leanSPHINCS verifier's profile (`../src/protocol/leanSphincs.ts`) names its signer's file, its seed label and its sizes; this file serves `LeanSphincsAdapter`, over the leanSPHINCS verifier (`ethereum/lean-sphincs`).
- **Interface (`src/lib.rs`):** Single shared buffer (`seed(32) | message(32) | publicKey | signature`, here 36 and 5,646 bytes) with `buffer`, `buffer_len`, `ls_keygen`, `ls_sign` (1 once it signed), `ls_verify`, and `clear`. It signs the message followed by four zero bytes, as the adapter has the verifier check it. The SDK checks `buffer_len` against the verifier's sizes.
- **License:** MIT, with `leansphincs-rs`'s notices ([`LICENSE-MIT`](./LICENSE-MIT)).

## Rebuild

Requires Rust 1.98.1 with the `wasm32-unknown-unknown` target, and Bun. From `packages/wallet/`:

```bash
bash lean-sphincs/build.sh
```

It builds the locked dependencies with their paths remapped, so `signer.wasm` rebuilds byte for byte, then regenerates the embedded module for `@slicekit/wallet/utils` (`bun run generate:lean-sphincs`).

## Verification

`../src/protocol/leanSphincsSigner.test.ts` checks `signer.wasm` against a known answer of the leanSPHINCS specification's Python signer (`ethereum/lean-sphincs`), the one `test/fixtures/leanSphincs.json` keeps beside the contracts.
