/**
 * leanVM's leanSPHINCS signer (`createSliceWalletLeanSphincsSigner`), which
 * the host loads from `lean-sphincs/signer.wasm` and hands to what signs
 * with a leanSPHINCS key: a seed's public key, and the seed's signature of a
 * 32-byte message, checked under `publicKey` before it is answered.
 */
export type SliceWalletLeanSphincsSigner = {
  publicKey: (seed: Uint8Array) => Uint8Array
  sign: (input: {
    message: Uint8Array
    publicKey: Uint8Array
    seed: Uint8Array
  }) => Uint8Array
}

/**
 * leanVM's signer run elsewhere, answering as `SliceWalletLeanSphincsSigner`
 * does: where the document can't compile WebAssembly, a worker that can.
 */
export type SliceWalletLeanSphincsRunner = {
  publicKey: (seed: Uint8Array) => Promise<Uint8Array>
  sign: (input: {
    message: Uint8Array
    publicKey: Uint8Array
    seed: Uint8Array
  }) => Promise<Uint8Array>
}

/**
 * Where leanVM's signer runs: compiled already (`wasm`), where WebAssembly
 * can't be compiled at run time (Cloudflare Workers, which import
 * `@slicekit/wallet/lean-sphincs/signer.wasm` as a module), or elsewhere
 * (`runner`). Without either, the embedded signer loads on first use.
 */
export type SliceWalletLeanSphincsOptions = {
  runner?: SliceWalletLeanSphincsRunner
  wasm?: WebAssembly.Module
}

/**
 * A leanSPHINCS verifier's variant: its key's and signature's bytes, the
 * gas a check of one signature takes on chain (measured, with a margin),
 * and the same check off chain, on a key and a signature of its sizes and a
 * 32-byte message.
 */
export type SliceWalletLeanSphincsProfile = {
  keyBytes: number
  signatureBytes: number
  verificationGas: bigint
  verify: (input: {
    message: Uint8Array
    publicKey: Uint8Array
    signature: Uint8Array
  }) => boolean
}
