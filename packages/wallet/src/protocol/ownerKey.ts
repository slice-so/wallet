import {
  type Address,
  concat,
  getAddress,
  type Hex,
  hexToBigInt,
  hexToBytes,
  isAddressEqual,
  keccak256,
  size,
  slice
} from "viem"
import {
  encodeSliceWalletCompositeKey,
  readSliceWalletCompositeKey
} from "./compositeKey"
import {
  isSliceWalletProfileContract,
  resolveSliceWalletDeploymentProfile,
  sliceWalletCurrentDeploymentProfileId,
  sliceWalletKernelV4Ep09R1DeploymentProfileId
} from "./kernel/deploymentProfiles"
import { requireSliceWalletLeanSphincsProfile } from "./leanSphincs"
import {
  isLocalOwnerCredential,
  readSliceWalletLocalOwnerKey
} from "./localOwner"
import type { SliceWalletRegisteredRootCredential } from "./types/account"
import type {
  SliceWalletOwnerKeyParts,
  SliceWalletOwnerVerifiers
} from "./types/compositeKey"

/*
 * A local extension owner is a standalone ERC-7913 leanSPHINCS signer.
 * A passkey owner represents one device: a passkey (its uncompressed
 * P-256 key, 65 bytes) and the leanSPHINCS key derived from it. On chain it
 * is one owner of WeightedValidator, an ERC-7913 signer: CompositeKeyVerifier
 * then a composite key (`compositeKey.ts`) whose two members must both sign,
 * the passkey under P256KeyVerifier (index 0), then the leanSPHINCS key under
 * its verifier (index 1), then a salt (`getSliceWalletOwnerSigner`). Every
 * approval of the owner's then needs both keys. Its id is the low 20 bytes of
 * the keccak of that signer (`getSliceWalletOwnerId`).
 *
 * An owner's key (`publicKey` everywhere) is that signer, so it names its
 * verifiers: a key keeps them whatever later deployments name. Every key
 * under the first released profile's (r1's) verifiers with no salt is written
 * short, as every r1 owner was recorded: its passkey's key then its
 * leanSPHINCS key (101 bytes), r1's verifiers implied. Any other is written as
 * the signer itself. Each owner has one form, so keys compare as bytes.
 */
const passkeyBytes = 65
const verifierBytes = 20
const saltBytes = 32

const verifiersOf = (profileId: string): SliceWalletOwnerVerifiers => {
  const { addresses } = resolveSliceWalletDeploymentProfile(profileId)
  return Object.freeze({
    composite: addresses.compositeKeyVerifier,
    leanSphincs: addresses.leanSphincsAdapter,
    passkey: addresses.p256KeyVerifier
  })
}

/** The verifiers of the owners a released deployment profile makes. */
export const getSliceWalletOwnerVerifiers = (
  profileId: string
): SliceWalletOwnerVerifiers => verifiersOf(profileId)

/** The verifiers a key written short names: the first released profile's. */
const shortFormVerifiers = verifiersOf(
  sliceWalletKernelV4Ep09R1DeploymentProfileId
)
const shortFormKeyBytes =
  passkeyBytes +
  requireSliceWalletLeanSphincsProfile(shortFormVerifiers.leanSphincs).keyBytes

/**
 * The verifiers new owners are made under: the current deployment
 * profile's, its composite key's, its passkey's and its leanSPHINCS key's.
 * An owner made before keeps the ones its key names.
 */
export const sliceWalletOwnerVerifiers = verifiersOf(
  sliceWalletCurrentDeploymentProfileId
)

/**
 * Matches a passkey owner's key in either form: short (its passkey's then its
 * leanSPHINCS key), or its signer (a verifier, then a composite key of two
 * members, a passkey's and a leanSPHINCS key's, and a salt of 0 or 32
 * bytes). `readSliceWalletOwnerKey` checks what the pattern can't.
 */
export const sliceWalletOwnerKeyPattern = new RegExp(
  `^0x(?:04[0-9a-fA-F]{${2 * (shortFormKeyBytes - 1)}}|[0-9a-fA-F]{40}02020054[0-9a-fA-F]{212}(?:[0-9a-fA-F]{2}){32,${64 + saltBytes}})$`
)

const ownerKeyError = () =>
  new Error("An owner's key is a passkey's and a leanSPHINCS key.")

const sameVerifiers = (
  left: SliceWalletOwnerVerifiers,
  right: SliceWalletOwnerVerifiers
) =>
  isAddressEqual(left.composite, right.composite) &&
  isAddressEqual(left.leanSphincs, right.leanSphincs) &&
  isAddressEqual(left.passkey, right.passkey)

/**
 * Whether an owner's key names `verifiers` (a profile's,
 * `getSliceWalletOwnerVerifiers`): false for one a later profile replaces,
 * whose passkey keeps signing under its own until its key is replaced (an
 * account change of `kind: "key"`). It throws for anything but an owner's
 * key.
 */
export const isSliceWalletOwnerKeyUnder = (
  publicKey: Hex,
  verifiers: SliceWalletOwnerVerifiers
) => {
  const local = readSliceWalletLocalOwnerKey(publicKey)
  return local
    ? isAddressEqual(local.verifier, verifiers.leanSphincs)
    : sameVerifiers(readSliceWalletOwnerKey(publicKey).verifiers, verifiers)
}

/**
 * Checks an owner's parts: a passkey's uncompressed key, a leanSPHINCS key
 * of its verifier's size, a salt of 0 or 32 bytes, and verifiers some
 * released profile names. It throws for anything else.
 */
const checkParts = ({
  leanSphincs,
  passkey,
  salt,
  verifiers
}: SliceWalletOwnerKeyParts) => {
  const leanSphincsProfile = isSliceWalletProfileContract(
    "leanSphincsAdapter",
    verifiers.leanSphincs
  )
    ? requireSliceWalletLeanSphincsProfile(verifiers.leanSphincs)
    : undefined
  if (
    size(passkey) !== passkeyBytes ||
    hexToBytes(passkey)[0] !== 4 ||
    leanSphincsProfile === undefined ||
    size(leanSphincs) !== leanSphincsProfile.keyBytes ||
    ![0, saltBytes].includes(size(salt)) ||
    !isSliceWalletProfileContract(
      "compositeKeyVerifier",
      verifiers.composite
    ) ||
    !isSliceWalletProfileContract("p256KeyVerifier", verifiers.passkey)
  )
    throw ownerKeyError()
}

/**
 * An owner's key's parts: its passkey's key, its leanSPHINCS key, its salt
 * and the verifiers it names. It throws for anything but an owner's key in
 * its one form.
 */
export const readSliceWalletOwnerKey = (
  publicKey: Hex
): SliceWalletOwnerKeyParts => {
  const bytes = hexToBytes(publicKey)
  // A signer is longer than the short form: its length tells them apart.
  if (bytes.length === shortFormKeyBytes) {
    if (bytes[0] !== 4) throw ownerKeyError()
    return {
      leanSphincs: slice(publicKey, passkeyBytes),
      passkey: slice(publicKey, 0, passkeyBytes),
      salt: "0x",
      verifiers: shortFormVerifiers
    }
  }
  if (bytes.length <= verifierBytes) throw ownerKeyError()
  const { members, salt, threshold } = (() => {
    try {
      return readSliceWalletCompositeKey(slice(publicKey, verifierBytes))
    } catch {
      throw ownerKeyError()
    }
  })()
  const [passkeySigner, leanSphincsSigner] = members
  if (
    threshold !== 2 ||
    members.length !== 2 ||
    passkeySigner === undefined ||
    leanSphincsSigner === undefined ||
    size(passkeySigner) !== verifierBytes + passkeyBytes - 1
  )
    throw ownerKeyError()
  const parts = {
    leanSphincs: slice(leanSphincsSigner, verifierBytes),
    passkey: concat(["0x04", slice(passkeySigner, verifierBytes)]),
    salt,
    verifiers: {
      composite: getAddress(slice(publicKey, 0, verifierBytes)),
      leanSphincs: getAddress(slice(leanSphincsSigner, 0, verifierBytes)),
      passkey: getAddress(slice(passkeySigner, 0, verifierBytes))
    }
  }
  checkParts(parts)
  // A key the short form writes is never written long, and only the short
  // form holds a passkey alone (leanSPHINCS pending).
  if (
    (salt === "0x" && sameVerifiers(parts.verifiers, shortFormVerifiers)) ||
    hexToBigInt(parts.leanSphincs) === 0n
  )
    throw ownerKeyError()
  return parts
}

/**
 * An owner's key from its passkey's and its leanSPHINCS key, under
 * `verifiers` (the current deployment's by default, which new owners are
 * made under) with `salt` (none by default), in its one form (a signer in
 * lowercase).
 */
export const encodeSliceWalletOwnerKey = ({
  leanSphincs,
  passkey,
  salt = "0x",
  verifiers = sliceWalletOwnerVerifiers
}: {
  leanSphincs: Hex
  passkey: Hex
  salt?: Hex
  verifiers?: SliceWalletOwnerVerifiers
}): Hex => {
  checkParts({ leanSphincs, passkey, salt, verifiers })
  if (salt === "0x" && sameVerifiers(verifiers, shortFormVerifiers))
    return concat([passkey, leanSphincs])
  if (hexToBigInt(leanSphincs) === 0n) throw ownerKeyError()
  return concat([
    verifiers.composite,
    encodeSliceWalletCompositeKey({
      members: [
        concat([verifiers.passkey, slice(passkey, 1)]),
        concat([verifiers.leanSphincs, leanSphincs])
      ],
      salt,
      threshold: 2
    })
  ]).toLowerCase() as Hex
}

/** An ERC-7913 signer's id in the weighted modules: the low 20 bytes of its keccak. */
export const getSliceWalletSignerId = (signer: Hex): Address =>
  getAddress(slice(keccak256(signer), 12))

/**
 * The members of an owner's composite key, each an ERC-7913 signer under
 * the verifier the key names: its passkey's (`x ‖ y` under P256KeyVerifier)
 * and its leanSPHINCS key's. Lowercase hex, as a signature carries them:
 * verifier addresses are checksummed.
 */
export const getSliceWalletOwnerSigners = (publicKey: Hex) => {
  const { leanSphincs, passkey, verifiers } = readSliceWalletOwnerKey(publicKey)
  const signer = (parts: Hex[]) => concat(parts).toLowerCase() as Hex
  return {
    leanSphincs: signer([verifiers.leanSphincs, leanSphincs]),
    passkey: signer([verifiers.passkey, slice(passkey, 1)])
  }
}

/**
 * An owner's composite key: its passkey's signer, then its leanSPHINCS
 * key's, both signing, then its salt.
 */
export const getSliceWalletOwnerCompositeKey = (publicKey: Hex): Hex => {
  const { leanSphincs, salt } = readSliceWalletOwnerKey(publicKey)
  const signers = getSliceWalletOwnerSigners(publicKey)
  // leanSPHINCS pending: a key whose leanSPHINCS half is zero is its passkey alone.
  if (hexToBigInt(leanSphincs) === 0n)
    return encodeSliceWalletCompositeKey({
      members: [signers.passkey],
      salt,
      threshold: 1
    })
  return encodeSliceWalletCompositeKey({
    members: [signers.passkey, signers.leanSphincs],
    salt,
    threshold: 2
  })
}

/**
 * An owner's ERC-7913 signer in lowercase hex. A local key is already its
 * signer. A passkey needs its verifier and composite key.
 */
export const getSliceWalletOwnerSigner = (publicKey: Hex): Hex => {
  if (readSliceWalletLocalOwnerKey(publicKey))
    return publicKey.toLowerCase() as Hex
  return concat([
    readSliceWalletOwnerKey(publicKey).verifiers.composite,
    getSliceWalletOwnerCompositeKey(publicKey)
  ]).toLowerCase() as Hex
}

/**
 * The owner's key whose signer `signer` is (`getSliceWalletOwnerSigner`):
 * what an owner's approval names. It throws for any other signer.
 */
export const readSliceWalletOwnerSigner = (signer: Hex): Hex => {
  if (readSliceWalletLocalOwnerKey(signer)) return signer.toLowerCase() as Hex
  const error = () => new Error("Not an owner's signer.")
  if (size(signer) <= verifierBytes) throw error()
  const { members, salt } = (() => {
    try {
      return readSliceWalletCompositeKey(slice(signer, verifierBytes))
    } catch {
      throw error()
    }
  })()
  const [passkey, leanSphincs] = members
  if (
    passkey === undefined ||
    size(passkey) !== verifierBytes + passkeyBytes - 1
  )
    throw error()
  const verifiers = {
    composite: getAddress(slice(signer, 0, verifierBytes)),
    // leanSPHINCS pending: a passkey alone names r1's leanSPHINCS verifier.
    leanSphincs:
      leanSphincs === undefined
        ? shortFormVerifiers.leanSphincs
        : getAddress(slice(leanSphincs, 0, verifierBytes)),
    passkey: getAddress(slice(passkey, 0, verifierBytes))
  }
  const publicKey = (() => {
    try {
      return encodeSliceWalletOwnerKey({
        leanSphincs:
          leanSphincs === undefined
            ? `0x${"00".repeat(shortFormKeyBytes - passkeyBytes)}`
            : slice(leanSphincs, verifierBytes),
        passkey: concat(["0x04", slice(passkey, verifierBytes)]),
        salt,
        verifiers
      })
    } catch {
      throw error()
    }
  })()
  if (getSliceWalletOwnerSigner(publicKey) !== signer.toLowerCase())
    throw error()
  return publicKey
}

/** An owner's id, as WeightedValidator holds it: its signer's. */
export const getSliceWalletOwnerId = (publicKey: Hex): Address =>
  getSliceWalletSignerId(getSliceWalletOwnerSigner(publicKey))

/** A standalone ERC-7913 leanSPHINCS signer. This is never a WebAuthn key. */
export const isSliceWalletLocalSigner = (key: Hex) => {
  try {
    return readSliceWalletLocalOwnerKey(key) !== null
  } catch {
    return false
  }
}

/** Targets index a local owner by the full signer hash. The signer is independent of a passkey. */
export const getSliceWalletLocalOwner = (signer: Hex) => {
  if (!isSliceWalletLocalSigner(signer))
    throw new Error("Invalid local leanSPHINCS owner.")
  return {
    credentialIdHash: keccak256(signer),
    publicKey: signer.toLowerCase() as Hex
  }
}

/** Expand immutable creation data. Never copy creation metadata into a target or proof. */
export const getSliceWalletCreationOwners = ({
  credentialIdHash,
  publicKey,
  creationLocalSigner
}: SliceWalletRegisteredRootCredential) => {
  const credential = { credentialIdHash, publicKey }
  if (isLocalOwnerCredential(credential)) {
    if (creationLocalSigner)
      throw new Error("A second local owner requires the full owner set.")
    return [credential]
  }
  readSliceWalletOwnerKey(publicKey)
  return creationLocalSigner === undefined
    ? [credential]
    : [credential, getSliceWalletLocalOwner(creationLocalSigner)]
}
