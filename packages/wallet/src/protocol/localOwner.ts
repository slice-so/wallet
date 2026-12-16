import {
  bytesToHex,
  type Hex,
  hexToBigInt,
  hexToBytes,
  isHex,
  keccak256
} from "viem"
import { sliceWalletLeanSphincsCurrentVerifier } from "./leanSphincs"
import { loadLeanSphincsSigner } from "./leanSphincsLoader"
import {
  encodeSliceWalletSessionSigner,
  readSliceWalletSessionSigner,
  sliceWalletSessionSignaturePattern,
  sliceWalletSessionSignerPattern
} from "./sessionKey"
import type { SliceWalletRegisteredRootCredential } from "./types"
import {
  encodeSliceWalletKeyApproval,
  readSliceWalletKeyApproval
} from "./weightedApproval"

/**
 * A local owner's public key is its full ERC-7913 signer. A passkey owner's
 * composite key has a different length. No pending or unknown verifier can
 * stand in for the one key that approves an operation on its own.
 */
export const readSliceWalletLocalOwnerKey = (publicKey: Hex) => {
  if (!sliceWalletSessionSignerPattern.test(publicKey)) return null
  const key = readSliceWalletSessionSigner(publicKey)
  if (hexToBigInt(key.publicKey) === 0n)
    throw new Error("A local owner needs a nonzero leanSPHINCS key.")
  return key
}

/**
 * Recognize an already verified local approval when attributing a grant.
 * This only identifies its signer and cannot verify its signature.
 */
export const readLocalApprovalSigner = (approval: Hex) => {
  const { signer, signature } = readSliceWalletKeyApproval(approval)
  return readSliceWalletLocalOwnerKey(signer) &&
    sliceWalletSessionSignaturePattern.test(signature)
    ? (signer.toLowerCase() as Hex)
    : null
}

/**
 * A local owner has no WebAuthn credential. Reject a local key labelled
 * with anything other than the hash of its entire signer.
 */
export const isLocalOwnerCredential = ({
  credentialIdHash,
  publicKey
}: SliceWalletRegisteredRootCredential) => {
  if (readSliceWalletLocalOwnerKey(publicKey) === null) return false
  if (credentialIdHash.toLowerCase() !== keccak256(publicKey))
    throw new Error("The local owner's identifier does not match its key.")
  return true
}

/**
 * One fresh owner per device and account. The host must persist the seed
 * encrypted before resolving saveSeed. The buffer is cleared on return or
 * failure and the credential contains only public data.
 */
export const generateSliceWalletLocalOwner = async ({
  saveSeed,
  wasm
}: {
  saveSeed: (
    seed: Uint8Array<ArrayBuffer>,
    owner: SliceWalletRegisteredRootCredential
  ) => Promise<void>
  wasm?: WebAssembly.Module
}): Promise<SliceWalletRegisteredRootCredential> => {
  const verifier = sliceWalletLeanSphincsCurrentVerifier
  const signer = await loadLeanSphincsSigner(verifier, wasm)
  const seed = crypto.getRandomValues(new Uint8Array(32))
  try {
    const publicKey = encodeSliceWalletSessionSigner(
      bytesToHex(signer.publicKey(seed)),
      verifier
    )
    const owner = { credentialIdHash: keccak256(publicKey), publicKey }
    await saveSeed(seed, owner)
    return owner
  } finally {
    seed.fill(0)
  }
}

/**
 * Sign WeightedValidator's 32-byte approval hash directly. readSeed supplies
 * a temporary decrypted buffer. The signer checks the signature against the
 * expected key and the seed is cleared even on a mismatch.
 */
export const signSliceWalletLocalOwnerApproval = async ({
  hash,
  publicKey,
  readSeed,
  wasm
}: {
  hash: Hex
  publicKey: Hex
  readSeed: () => Promise<Uint8Array>
  wasm?: WebAssembly.Module
}): Promise<Hex> => {
  const key = readSliceWalletLocalOwnerKey(publicKey)
  if (!key || !isHex(hash, { strict: true }) || hash.length !== 66)
    throw new Error(
      "A local approval needs its owner's key and a 32-byte hash."
    )
  const signer = await loadLeanSphincsSigner(key.verifier, wasm)
  const seed = await readSeed()
  try {
    const signature = signer.sign({
      message: hexToBytes(hash),
      publicKey: hexToBytes(key.publicKey),
      seed
    })
    return encodeSliceWalletKeyApproval({
      signature: bytesToHex(signature),
      signer: publicKey
    })
  } finally {
    seed.fill(0)
  }
}
