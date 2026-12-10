import { type Address, bytesToHex, getAddress, keccak256 } from "viem"
import {
  requireSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsCurrentVerifier
} from "./leanSphincs"
import {
  loadLeanSphincsSigner,
  verifySliceWalletLeanSphincs
} from "./leanSphincsLoader"
import type {
  SliceWalletLeanSphincsOptions,
  SliceWalletLeanSphincsSigner
} from "./types/leanSphincs"

/*
 * leanSPHINCS for anyone: post-quantum, hash-based signatures that the
 * leanSPHINCS verifier contract checks on every chain. A signature covers the
 * keccak-256 hash of the data, the 32 bytes a contract passes the verifier.
 * A private key is its 32-byte seed then its public key, so signing never
 * derives the public key again. Keys and signatures are their verifier's
 * (`verifier`, the current deployment's by default), whose variant its own
 * signer makes.
 */

const seedBytes = 32

/** Where a key's verifier signs: given a runner, a compiled signer or neither. */
type Options = SliceWalletLeanSphincsOptions & { verifier?: Address }

/** A signer that answers for `verifier`, however `options` runs it. */
const loadSigner = (
  verifier: Address,
  options?: SliceWalletLeanSphincsOptions
): Promise<{
  publicKey: (seed: Uint8Array) => Uint8Array | Promise<Uint8Array>
  sign: (
    input: Parameters<SliceWalletLeanSphincsSigner["sign"]>[0]
  ) => Uint8Array | Promise<Uint8Array>
}> => {
  const runner = options?.runner
  if (runner !== undefined)
    return Promise.resolve({
      publicKey: (seed: Uint8Array) => runner.publicKey(seed, verifier),
      sign: (input: Parameters<SliceWalletLeanSphincsSigner["sign"]>[0]) =>
        runner.sign({ ...input, verifier })
    })
  return loadLeanSphincsSigner(verifier, options?.wasm)
}

const verifierOf = (options?: Options) =>
  getAddress(options?.verifier ?? sliceWalletLeanSphincsCurrentVerifier)

const digest = (data: string | Uint8Array) =>
  keccak256(
    typeof data === "string" ? new TextEncoder().encode(data) : data,
    "bytes"
  )

export const leanSphincs = {
  /** A new key pair from 32 random bytes, under `verifier`. */
  generateKey: async (options?: Options) => {
    const verifier = verifierOf(options)
    const { keyBytes } = requireSliceWalletLeanSphincsProfile(verifier)
    const signer = await loadSigner(verifier, options)
    const seed = crypto.getRandomValues(new Uint8Array(seedBytes))
    const publicKey = await signer.publicKey(seed)
    const privateKey = new Uint8Array(seedBytes + keyBytes)
    privateKey.set(seed)
    privateKey.set(publicKey, seedBytes)
    seed.fill(0)
    return { privateKey, publicKey }
  },

  /**
   * The signature of `data` (text is UTF-8) by a key under `verifier`, of
   * that verifier's size. It is checked under the private key's public key
   * before it is returned.
   */
  sign: async (
    privateKey: Uint8Array,
    data: string | Uint8Array,
    options?: Options
  ) => {
    const verifier = verifierOf(options)
    const { keyBytes } = requireSliceWalletLeanSphincsProfile(verifier)
    if (privateKey.length !== seedBytes + keyBytes)
      throw new Error(
        `A leanSPHINCS private key is ${seedBytes + keyBytes} bytes.`
      )
    const signer = await loadSigner(verifier, options)
    return signer.sign({
      message: digest(data),
      publicKey: privateKey.subarray(seedBytes),
      seed: privateKey.subarray(0, seedBytes)
    })
  },

  /**
   * Whether `signature` is `publicKey`'s signature of `data` under
   * `verifier`, as the verifier contract answers for its keccak-256 hash,
   * checked by the verifier's signer (`wasm` where given). Anything
   * malformed is false.
   */
  verify: (
    publicKey: Uint8Array,
    {
      data,
      signature,
      verifier,
      wasm
    }: {
      data: string | Uint8Array
      signature: Uint8Array
      verifier?: Address
      wasm?: WebAssembly.Module
    }
  ) =>
    verifySliceWalletLeanSphincs({
      message: bytesToHex(digest(data)),
      publicKey: bytesToHex(publicKey),
      signature: bytesToHex(signature),
      ...(verifier === undefined ? {} : { verifier }),
      ...(wasm === undefined ? {} : { leanSphincs: { wasm } })
    })
}
