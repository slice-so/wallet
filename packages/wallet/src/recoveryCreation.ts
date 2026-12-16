import {
  type Address,
  bytesToHex,
  concatBytes,
  getAddress,
  type Hex,
  hexToBytes,
  isHex,
  size
} from "viem"
import {
  encodeSliceWalletRootValidatorData,
  getSliceWalletRecoveryCredentialAt,
  readSliceWalletCreationOwners
} from "./protocol/accountPrediction"
import { sliceWalletAccountTargetOwnerLimit } from "./protocol/accountTarget"
import {
  requireSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsVerifiers
} from "./protocol/leanSphincs"
import { encodeSliceWalletOwnerKey } from "./protocol/ownerKey"
import type { SliceWalletRegisteredRootCredential } from "./protocol/types/account"
import type { SliceWalletRecoveryCodePayload } from "./types/recovery"

export const recoveryCreationOwners = (
  {
    accountIndex,
    credentialIdHash,
    credentialPublicKey,
    creationLocalSigner,
    creationOwners
  }: Pick<
    SliceWalletRecoveryCodePayload,
    | "accountIndex"
    | "credentialIdHash"
    | "credentialPublicKey"
    | "creationLocalSigner"
    | "creationOwners"
  >,
  index = accountIndex
) =>
  readSliceWalletCreationOwners({
    ...getSliceWalletRecoveryCredentialAt(
      {
        credentialIdHash,
        publicKey: credentialPublicKey,
        ...(creationLocalSigner ? { creationLocalSigner } : {})
      },
      accountIndex,
      BigInt(index)
    ),
    ...(creationOwners ? { creationOwners } : {})
  })

/** The verifiers after the version: the seed key's, then the owner's three. */
const verifiersBytes = 80
const saltBytes = 32
/** The most bytes the version 5 keys take before the guardians. */
const passkeyCreationMaxBytes =
  verifiersBytes +
  Math.max(
    ...sliceWalletLeanSphincsVerifiers.map(
      (verifier) => requireSliceWalletLeanSphincsProfile(verifier).keyBytes
    )
  ) +
  1 +
  saltBytes
/**
 * The keys after the version, the owner's passkey key given: the seed key's
 * verifier, and the owner's key from its verifiers, its leanSPHINCS key and
 * its salt; with the bytes they take.
 */
export const decodePasskeyCreation = (bytes: Uint8Array, passkey: Hex) => {
  const invalid = () => new Error("Recovery code keys are invalid.")
  if (bytes.length < verifiersBytes) throw invalid()
  const [leanSphincsVerifier, composite, passkeyVerifier, ownerLeanSphincs] = [
    0, 20, 40, 60
  ].map((at) => getAddress(bytesToHex(bytes.slice(at, at + 20)))) as [
    Address,
    Address,
    Address,
    Address
  ]
  try {
    requireSliceWalletLeanSphincsProfile(leanSphincsVerifier)
    const { keyBytes } = requireSliceWalletLeanSphincsProfile(ownerLeanSphincs)
    const saltAt = verifiersBytes + keyBytes
    const saltLength = bytes[saltAt]
    if (
      saltLength === undefined ||
      (saltLength !== 0 && saltLength !== saltBytes) ||
      bytes.length < saltAt + 1 + saltLength
    )
      throw invalid()
    return {
      credentialPublicKey: encodeSliceWalletOwnerKey({
        leanSphincs: bytesToHex(bytes.slice(verifiersBytes, saltAt)),
        passkey,
        salt: bytesToHex(bytes.slice(saltAt + 1, saltAt + 1 + saltLength)),
        verifiers: {
          composite,
          leanSphincs: ownerLeanSphincs,
          passkey: passkeyVerifier
        }
      }),
      leanSphincsVerifier,
      length: saltAt + 1 + saltLength
    }
  } catch {
    throw invalid()
  }
}

// Version 6 follows the seed verifier with a count and a length-prefixed key
// for the primary id (already in the header), then id and key for each other
// owner. Sort the additional owners by id to give a code just one encoding.
export const recoveryCreationMaxBytes = Math.max(
  passkeyCreationMaxBytes,
  20 + 1 + sliceWalletAccountTargetOwnerLimit * (32 + 1 + 255)
)

export const encodeRecoveryCreation = (
  payload: SliceWalletRecoveryCodePayload
) => {
  const owners = recoveryCreationOwners(payload)
  encodeSliceWalletRootValidatorData(owners)
  const key = (value: Hex) => {
    if (size(value) > 255) throw new Error("Recovery owner key is too long.")
    return [new Uint8Array([size(value)]), hexToBytes(value)]
  }
  const other = owners
    .filter(
      (owner) =>
        owner.credentialIdHash.toLowerCase() !==
        payload.credentialIdHash.toLowerCase()
    )
    .sort((a, b) =>
      a.credentialIdHash
        .toLowerCase()
        .localeCompare(b.credentialIdHash.toLowerCase())
    )
  return concatBytes([
    new Uint8Array([owners.length]),
    ...key(payload.credentialPublicKey),
    ...other.flatMap(({ credentialIdHash, publicKey }) => {
      if (
        !isHex(credentialIdHash, { strict: true }) ||
        credentialIdHash.length !== 66
      )
        throw new Error("Recovery owner id is invalid.")
      return [hexToBytes(credentialIdHash), ...key(publicKey)]
    })
  ])
}

export const decodeRecoveryCreation = (
  bytes: Uint8Array,
  credentialIdHash: Hex
) => {
  const invalid = () => new Error("Recovery creation owners are invalid.")
  const leanSphincsVerifier = getAddress(bytesToHex(bytes.slice(0, 20)))
  requireSliceWalletLeanSphincsProfile(leanSphincsVerifier)
  const count = bytes[20] ?? 0
  if (count < 1 || count > sliceWalletAccountTargetOwnerLimit) throw invalid()
  let at = 21
  const read = (length: number) => {
    if (!length || at + length > bytes.length) throw invalid()
    const value = bytesToHex(bytes.subarray(at, at + length))
    at += length
    return value
  }
  const owners: SliceWalletRegisteredRootCredential[] = []
  for (let index = 0; index < count; index++) {
    const id = index === 0 ? credentialIdHash : read(32)
    const publicKey = read(bytes[at++] ?? 0)
    owners.push({ credentialIdHash: id, publicKey })
  }
  const first = owners[0]
  if (!first) throw invalid()
  encodeSliceWalletRootValidatorData(owners)
  return {
    credentialPublicKey: first.publicKey,
    leanSphincsVerifier,
    length: at,
    ...(count > 1 ? { creationOwners: owners } : {})
  }
}
