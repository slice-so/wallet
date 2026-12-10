import {
  type Address,
  getAddress,
  type Hex,
  hexToBytes,
  isHex,
  size
} from "viem"
import {
  getSliceWalletLeanSphincsProfile,
  requireSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsCurrentVerifier
} from "./leanSphincs"
import { createSliceWalletLeanSphincsSigner } from "./leanSphincsSigner"
import type {
  SliceWalletLeanSphincsOptions,
  SliceWalletLeanSphincsSigner
} from "./types/leanSphincs"

/*
 * Each leanSPHINCS verifier's signer, loaded once from its WebAssembly: the
 * module a host passes (`wasm`), or the embedded one. One instance signs and
 * verifies.
 */

/**
 * A verifier's signer that couldn't load (on Workers, no `wasm` was passed):
 * checks rethrow it rather than read a signature they never checked as false.
 */
export class SliceWalletLeanSphincsLoadError extends Error {}

const loadError = (error: Error) =>
  new SliceWalletLeanSphincsLoadError(
    `leanSPHINCS signer couldn't load: ${error.message}`,
    { cause: error }
  )

const embedded = new Map<Address, Promise<SliceWalletLeanSphincsSigner>>()
const compiled = new WeakMap<
  WebAssembly.Module,
  Map<Address, Promise<SliceWalletLeanSphincsSigner>>
>()

/** The embedded WebAssembly of a verifier's signer, by its file. */
const embeddedWasm = async (file: "signer.wasm") => {
  switch (file) {
    case "signer.wasm": {
      const { leanSphincsSignerWasm } = await import("#lean-sphincs-wasm")
      return Uint8Array.from(atob(leanSphincsSignerWasm), (character) =>
        character.charCodeAt(0)
      )
    }
  }
}

/** The signer of `verifier`, from `wasm` where given, else the embedded one. */
export const loadLeanSphincsSigner = (
  verifier: Address,
  wasm?: WebAssembly.Module
): Promise<SliceWalletLeanSphincsSigner> => {
  if (wasm !== undefined) {
    const signers = compiled.get(wasm) ?? new Map()
    compiled.set(wasm, signers)
    let signer = signers.get(verifier)
    if (signer === undefined) {
      signer = createSliceWalletLeanSphincsSigner(wasm, verifier).catch(
        (error: Error) => {
          throw loadError(error)
        }
      )
      signers.set(verifier, signer)
    }
    return signer
  }
  // The embedded signer loads on first use.
  let signer = embedded.get(verifier)
  if (signer === undefined) {
    signer = embeddedWasm(
      requireSliceWalletLeanSphincsProfile(verifier).signerWasm
    )
      .then((bytes) => createSliceWalletLeanSphincsSigner(bytes, verifier))
      .catch((error: Error) => {
        embedded.delete(verifier)
        throw loadError(error)
      })
    embedded.set(verifier, signer)
  }
  return signer
}

/**
 * Whether `signature` is `publicKey`'s leanSPHINCS signature of the 32-byte
 * `message` under `verifier`, the current deployment's by default, checked
 * by its signer (`leanSphincs.wasm` where given, as Workers need, else the
 * embedded one). A verifier Slice doesn't know, a key or signature of another
 * size than its, and anything malformed verify as false. It throws only where
 * the signer can't load (`SliceWalletLeanSphincsLoadError`).
 */
export const verifySliceWalletLeanSphincs = async ({
  leanSphincs,
  message,
  publicKey,
  signature,
  verifier = sliceWalletLeanSphincsCurrentVerifier
}: {
  leanSphincs?: Pick<SliceWalletLeanSphincsOptions, "wasm">
  message: Hex
  publicKey: Hex
  signature: Hex
  verifier?: Address
}): Promise<boolean> => {
  const profile = getSliceWalletLeanSphincsProfile(verifier)
  if (
    profile === undefined ||
    ![message, publicKey, signature].every((value) =>
      isHex(value, { strict: true })
    ) ||
    size(message) !== 32 ||
    size(publicKey) !== profile.keyBytes ||
    size(signature) !== profile.signatureBytes
  )
    return false
  const signer = await loadLeanSphincsSigner(
    getAddress(verifier),
    leanSphincs?.wasm
  )
  return signer.verify({
    message: hexToBytes(message),
    publicKey: hexToBytes(publicKey),
    signature: hexToBytes(signature)
  })
}
