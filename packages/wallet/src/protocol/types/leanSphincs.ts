import type { Address } from "viem"

/**
 * The leanSPHINCS signer for one verifier
 * (`createSliceWalletLeanSphincsSigner`), which the host loads from the
 * verifier's WebAssembly and hands to what signs with a leanSPHINCS key: a
 * seed's public key, and the seed's signature of a 32-byte message, checked
 * under `publicKey` before it is answered, both of the verifier's sizes; and
 * what checks a signature off chain (`verifySliceWalletLeanSphincs`).
 */
export type SliceWalletLeanSphincsSigner = {
  publicKey: (seed: Uint8Array) => Uint8Array
  sign: (input: {
    message: Uint8Array
    publicKey: Uint8Array
    seed: Uint8Array
  }) => Uint8Array
  verify: (input: {
    message: Uint8Array
    publicKey: Uint8Array
    signature: Uint8Array
  }) => boolean
}

/**
 * The leanSPHINCS signer run elsewhere, answering as
 * `SliceWalletLeanSphincsSigner` does for the leanSPHINCS verifier each
 * request names: where the document can't compile WebAssembly, a worker that
 * can.
 */
export type SliceWalletLeanSphincsRunner = {
  publicKey: (seed: Uint8Array, verifier: Address) => Promise<Uint8Array>
  sign: (input: {
    message: Uint8Array
    publicKey: Uint8Array
    seed: Uint8Array
    verifier: Address
  }) => Promise<Uint8Array>
}

/**
 * Where the leanSPHINCS signer runs: compiled already (`wasm`, the verifier's
 * `signerWasm`), where WebAssembly can't be compiled at run time
 * (Cloudflare Workers, which import
 * `@slicekit/wallet/lean-sphincs/signer.wasm` as a module), or elsewhere
 * (`runner`). Without either, the embedded signer loads on first use.
 * Verifying takes `wasm` alone: a runner signs, and never verifies.
 */
export type SliceWalletLeanSphincsOptions = {
  runner?: SliceWalletLeanSphincsRunner
  wasm?: WebAssembly.Module
}

/**
 * A leanSPHINCS verifier's variant: its key's and signature's bytes, the
 * gas a check of one signature takes on chain (measured, with a margin),
 * and its signer, which makes its keys and checks its signatures off chain.
 */
export type SliceWalletLeanSphincsProfile = {
  keyBytes: number
  /**
   * The HKDF-SHA-256 label a seed is derived under from a passkey's PRF
   * output (`deriveSliceWalletLeanSphincsSeed`). It names the verifier's
   * parameter set, and each verifier takes its own: no seed serves two
   * verifiers, so a key under another verifier is a new key.
   */
  seedLabel: string
  signatureBytes: number
  /**
   * The signer for the variant: its WebAssembly's file in
   * `@slicekit/wallet/lean-sphincs/`, whose one buffer is
   * `seed(32) ‖ message(32) ‖ key ‖ signature`, of the variant's sizes.
   */
  signerWasm: "signer.wasm"
  verificationGas: bigint
}
