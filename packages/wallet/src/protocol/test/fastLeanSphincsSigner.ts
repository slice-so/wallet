import { PublicKey, Secp256k1, Signature } from "ox"
import { bytesToHex, concat, hexToBytes, keccak256 } from "viem"
import {
  sliceWalletLeanSphincsKeyBytes,
  sliceWalletLeanSphincsSignatureBytes
} from "../leanSphincs"
import type { SliceWalletLeanSphincsSigner } from "../types/leanSphincs"

/*
 * Fast test-only leanSPHINCS stand-in backed by secp256k1. Produces exact
 * 36-byte public keys (3-byte `"SLT"` tag + 33-byte compressed pubkey) and
 * 5,646-byte signatures (65-byte secp256k1 signature + keccak-seeded padding),
 * so non-crypto off-chain tests keep full key/message/byte-tamper checking at
 * <1ms instead of ~1s per WASM keygen/sign. Never used for onchain EVM proofs.
 */
const keyTag = Uint8Array.of(0x53, 0x4c, 0x54)
const signatureCoreBytes = 65

const bytesEqual = (a: Uint8Array, b: Uint8Array) => {
  if (a.length !== b.length) return false
  for (let index = 0; index < a.length; index += 1) {
    if (a[index] !== b[index]) return false
  }
  return true
}

const privateKeyOf = (seed: Uint8Array) => {
  if (seed.length !== 32) throw new Error("A leanSPHINCS seed is 32 bytes.")
  return keccak256(concat([keyTag, seed]))
}

/** Whether `publicKey` was made by `createFastTestLeanSphincsSigner`. */
export const isFastTestLeanSphincsKey = (publicKey: Uint8Array) =>
  publicKey.length === sliceWalletLeanSphincsKeyBytes &&
  publicKey[0] === keyTag[0] &&
  publicKey[1] === keyTag[1] &&
  publicKey[2] === keyTag[2]

/** A fast deterministic stand-in for `SliceWalletLeanSphincsSigner` in tests. */
export const createFastTestLeanSphincsSigner =
  (): SliceWalletLeanSphincsSigner => {
    const publicKey = (seed: Uint8Array) => {
      const compressed = PublicKey.toBytes(
        PublicKey.compress(
          Secp256k1.getPublicKey({ privateKey: privateKeyOf(seed) })
        )
      )
      const out = new Uint8Array(sliceWalletLeanSphincsKeyBytes)
      out.set(keyTag, 0)
      out.set(compressed, keyTag.length)
      return out
    }

    return {
      publicKey,
      sign: ({ message, publicKey: expectedKey, seed }) => {
        const privateKey = privateKeyOf(seed)
        if (
          message.length !== 32 ||
          expectedKey.length !== sliceWalletLeanSphincsKeyBytes
        )
          throw new Error(
            `A leanSPHINCS message is 32 bytes, and its key ${sliceWalletLeanSphincsKeyBytes}.`
          )
        const derived = publicKey(seed)
        if (!bytesEqual(derived, expectedKey))
          throw new Error("The leanSPHINCS signature isn't the owner's.")
        const core = Signature.toBytes(
          Secp256k1.sign({ payload: bytesToHex(message), privateKey })
        )
        const pad = hexToBytes(keccak256(core))
        const out = new Uint8Array(sliceWalletLeanSphincsSignatureBytes)
        out.set(core, 0)
        for (
          let index = signatureCoreBytes;
          index < sliceWalletLeanSphincsSignatureBytes;
          index += 1
        ) {
          out[index] = pad[(index - signatureCoreBytes) & 31] ?? 0
        }
        return out
      },
      verify: ({ message, publicKey: key, signature }) => {
        if (
          message.length !== 32 ||
          !isFastTestLeanSphincsKey(key) ||
          signature.length !== sliceWalletLeanSphincsSignatureBytes
        )
          return false
        const core = signature.subarray(0, signatureCoreBytes)
        const pad = hexToBytes(keccak256(core))
        for (
          let index = signatureCoreBytes;
          index < sliceWalletLeanSphincsSignatureBytes;
          index += 1
        ) {
          if (signature[index] !== pad[(index - signatureCoreBytes) & 31])
            return false
        }
        try {
          return Secp256k1.verify({
            payload: bytesToHex(message),
            publicKey: PublicKey.fromBytes(key.subarray(keyTag.length)),
            signature: Signature.fromBytes(core)
          })
        } catch {
          return false
        }
      }
    }
  }
