import { bytesToHex, keccak256 } from "viem"
import {
  sliceWalletLeanSphincsKeyBytes,
  verifySliceWalletLeanSphincs
} from "./leanSphincs"
import { createSliceWalletLeanSphincsSigner } from "./leanSphincsSigner"
import type {
  SliceWalletLeanSphincsOptions,
  SliceWalletLeanSphincsSigner
} from "./types/leanSphincs"

/*
 * leanSPHINCS for anyone: post-quantum, hash-based signatures that the
 * leanSPHINCS verifier contract checks on every chain. A signature covers the
 * keccak-256 hash of the data, the 32 bytes a contract passes the verifier.
 * A private key is its 32-byte seed then its public key, so signing never
 * derives the public key again. Keys and signatures are the current
 * deployment's verifier's (`sliceWalletLeanSphincsProfile`), whose variant
 * leanVM's signer makes.
 */

const seedBytes = 32

let embedded: Promise<SliceWalletLeanSphincsSigner> | undefined
const compiled = new WeakMap<
  WebAssembly.Module,
  Promise<SliceWalletLeanSphincsSigner>
>()

const loadSigner = (options?: SliceWalletLeanSphincsOptions) => {
  if (options?.runner !== undefined) return Promise.resolve(options.runner)
  const wasm = options?.wasm
  if (wasm !== undefined) {
    let signer = compiled.get(wasm)
    if (signer === undefined) {
      signer = createSliceWalletLeanSphincsSigner(wasm)
      compiled.set(wasm, signer)
    }
    return signer
  }
  // The embedded signer loads on first use, so verifying alone never does.
  embedded ??= import("./leanSphincsWasm")
    .then(({ leanSphincsSignerWasm }) =>
      createSliceWalletLeanSphincsSigner(
        Uint8Array.from(atob(leanSphincsSignerWasm), (character) =>
          character.charCodeAt(0)
        )
      )
    )
    .catch((error: Error) => {
      embedded = undefined
      throw error
    })
  return embedded
}

const digest = (data: string | Uint8Array) =>
  keccak256(
    typeof data === "string" ? new TextEncoder().encode(data) : data,
    "bytes"
  )

export const leanSphincs = {
  /** A new key pair from 32 random bytes. */
  generateKey: async (options?: SliceWalletLeanSphincsOptions) => {
    const signer = await loadSigner(options)
    const seed = crypto.getRandomValues(new Uint8Array(seedBytes))
    const publicKey = await signer.publicKey(seed)
    const privateKey = new Uint8Array(
      seedBytes + sliceWalletLeanSphincsKeyBytes
    )
    privateKey.set(seed)
    privateKey.set(publicKey, seedBytes)
    seed.fill(0)
    return { privateKey, publicKey }
  },

  /**
   * The signature of `data` (text is UTF-8), of the current deployment's
   * verifier's size. It is checked
   * under the private key's public key before it is returned.
   */
  sign: async (
    privateKey: Uint8Array,
    data: string | Uint8Array,
    options?: SliceWalletLeanSphincsOptions
  ) => {
    if (privateKey.length !== seedBytes + sliceWalletLeanSphincsKeyBytes)
      throw new Error(
        `A leanSPHINCS private key is ${seedBytes + sliceWalletLeanSphincsKeyBytes} bytes.`
      )
    const signer = await loadSigner(options)
    return signer.sign({
      message: digest(data),
      publicKey: privateKey.subarray(seedBytes),
      seed: privateKey.subarray(0, seedBytes)
    })
  },

  /**
   * Whether `signature` is `publicKey`'s signature of `data`, as the verifier
   * contract answers for its keccak-256 hash. Anything malformed is false.
   */
  verify: (
    publicKey: Uint8Array,
    { data, signature }: { data: string | Uint8Array; signature: Uint8Array }
  ) =>
    verifySliceWalletLeanSphincs({
      message: bytesToHex(digest(data)),
      publicKey: bytesToHex(publicKey),
      signature: bytesToHex(signature)
    })
}
