import type { Hex } from "viem"
import { isLocalOwnerCredential } from "./protocol/localOwner"
import {
  getSliceWalletLocalOwner,
  isSliceWalletLocalSigner,
  sliceWalletOwnerKeyPattern
} from "./protocol/ownerKey"
import type { SliceWalletRegisteredRootCredential } from "./protocol/types"
import { getSliceWalletCredentialIdHash } from "./registry"

/** A key that can hold the root alone: a passkey's, or a local owner's signer. */
export const isRecoveryOwnerKey = (publicKey: Hex) =>
  sliceWalletOwnerKeyPattern.test(publicKey) ||
  isSliceWalletLocalSigner(publicKey)

/** An owner's key under its own name: a local owner's is its signer's hash. */
export const isRecoveryOwnerCredential = (
  credential: SliceWalletRegisteredRootCredential
) => {
  if (sliceWalletOwnerKeyPattern.test(credential.publicKey)) return true
  try {
    return isLocalOwnerCredential(credential)
  } catch {
    return false
  }
}

/**
 * The name the root knows a replacement by. A passkey's is its WebAuthn
 * credential's hash. A local owner has no such credential: the host's id
 * only finds its encrypted key, and its signer's hash names it.
 */
export const recoveredCredentialHash = (id: string, key: Hex) =>
  isSliceWalletLocalSigner(key)
    ? getSliceWalletLocalOwner(key).credentialIdHash
    : getSliceWalletCredentialIdHash(id)
