import {
  type Address,
  bytesToHex,
  concat,
  getAddress,
  type Hex,
  isHex,
  keccak256,
  maxUint128,
  size,
  slice,
  stringToBytes,
  toHex
} from "viem"
import { kernelDummyEcdsaSignature } from "./kernel/constants"
import {
  getSliceWalletLeanSphincsProfile,
  requireSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsVerifiers
} from "./leanSphincs"
import { verifySliceWalletLeanSphincs } from "./leanSphincsLoader"
import { leanSphincs } from "./leanSphincsUtils"
import { getSliceWalletSignerId, sliceWalletOwnerVerifiers } from "./ownerKey"
import type { SliceWalletAppPermissionJsonValue } from "./types/appPermission"
import type { SliceWalletLeanSphincsOptions } from "./types/leanSphincs"
import { encodeSliceWalletKeyApproval } from "./weightedApproval"

/*
 * A checkout, store-management or app grant key, and a recovery code's key,
 * is one leanSPHINCS key, which CosignedSessionSigner or WeightedSigner
 * names as an ERC-7913 signer: the leanSPHINCS verifier's address, then the
 * key, of that verifier's size. Keys are made under the current
 * deployment's verifier, and a key keeps the verifier its signer names: its
 * sizes and gas are that verifier's (`getSliceWalletLeanSphincsProfile`).
 * Its id is the low 20 bytes of the signer's keccak
 * (`getSliceWalletSignerId`), as the contracts'. For the chain a co-signed
 * key signs each operation's proposal hash, and an app grant's or a
 * recovery code's key its WeightedSigner approval; for Slice's API and the
 * registry, the keccak-256 of the message a proof covers.
 */

const hexOfLengths = (lengths: readonly number[]) =>
  [...new Set(lengths)].map((bytes) => `[0-9a-fA-F]{${2 * bytes}}`).join("|")

const profiles = sliceWalletLeanSphincsVerifiers.map((verifier) => {
  const profile = getSliceWalletLeanSphincsProfile(verifier)
  if (profile === undefined) throw new Error("A verifier has no profile.")
  return profile
})

/**
 * Matches a session key's signer: a verifier's address, then a key of a
 * size some leanSPHINCS verifier Slice knows takes.
 */
export const sliceWalletSessionSignerPattern = new RegExp(
  `^0x[0-9a-fA-F]{40}(?:${hexOfLengths(profiles.map(({ keyBytes }) => keyBytes))})$`
)

/** Matches a signature of a size some leanSPHINCS verifier Slice knows takes. */
export const sliceWalletSessionSignaturePattern = new RegExp(
  `^0x(?:${hexOfLengths(profiles.map(({ signatureBytes }) => signatureBytes))})$`
)

/**
 * A leanSPHINCS key's signer under `verifier` (the current deployment's by
 * default; a recovery code's names its own), lowercase. It throws for a
 * verifier Slice knows no leanSPHINCS verifier at, or a key of another size
 * than its.
 */
export const encodeSliceWalletSessionSigner = (
  publicKey: Hex,
  verifier: Address = sliceWalletOwnerVerifiers.leanSphincs
) => {
  const { keyBytes } = requireSliceWalletLeanSphincsProfile(verifier)
  if (size(publicKey) !== keyBytes)
    throw new Error(`A leanSPHINCS key is ${keyBytes} bytes.`)
  return concat([getAddress(verifier), publicKey]).toLowerCase() as Hex
}

/**
 * A session key's verifier, that verifier's profile and the key. It throws
 * for a signer under a verifier Slice doesn't know, or a key of another
 * size than its.
 */
const readSigner = (signer: Hex) => {
  const verifier = isHex(signer, { strict: true })
    ? getAddress(slice(signer, 0, Math.min(20, size(signer))))
    : undefined
  const profile =
    verifier === undefined
      ? undefined
      : getSliceWalletLeanSphincsProfile(verifier)
  if (
    verifier === undefined ||
    profile === undefined ||
    !sliceWalletSessionSignerPattern.test(signer) ||
    size(signer) !== 20 + profile.keyBytes
  )
    throw new Error("A session key is a leanSPHINCS key under its verifier.")
  return { profile, publicKey: slice(signer, 20), verifier }
}

/**
 * `value` as a session key's signer in canonical (lowercase) hex, under a
 * leanSPHINCS verifier Slice knows. It throws, naming `label`, for anything
 * else.
 */
export const parseSliceWalletSessionSigner = (
  value: SliceWalletAppPermissionJsonValue | undefined,
  label: string
) => {
  if (
    typeof value !== "string" ||
    value !== value.toLowerCase() ||
    !sliceWalletSessionSignerPattern.test(value)
  )
    throw new Error(
      `${label} must be canonical ${[...new Set(profiles.map(({ keyBytes }) => 20 + keyBytes))].join("- or ")}-byte hex.`
    )
  readSigner(value as Hex)
  return value as Hex
}

/**
 * A session key's verifier and leanSPHINCS key, from its signer. It throws
 * for a signer under a verifier Slice doesn't know, or a key of another size
 * than its.
 */
export const readSliceWalletSessionSigner = (signer: Hex) => {
  const { publicKey, verifier } = readSigner(signer)
  return { publicKey, verifier }
}

/**
 * A session's signer id, its leanSPHINCS signer's: a checkout,
 * store-management or app grant key's alike.
 */
export const getSliceWalletSessionSignerId = (publicKey: Hex) => {
  readSliceWalletSessionSigner(publicKey)
  return getSliceWalletSignerId(publicKey)
}

/**
 * A new co-signed key: its private key (its seed, then its key, as
 * `leanSphincs` keeps it), its signer and its id.
 */
export const generateSliceWalletSessionKey = async (
  options?: SliceWalletLeanSphincsOptions
) => {
  const { privateKey, publicKey } = await leanSphincs.generateKey(options)
  const signer = encodeSliceWalletSessionSigner(bytesToHex(publicKey))
  return {
    privateKey,
    publicKey: signer,
    signerId: getSliceWalletSignerId(signer)
  }
}

/**
 * The key's signature of the keccak-256 of `message`: a proof's message, or
 * a proposal's encoding (`encodeSliceWalletSessionProposal`), whose hash the
 * contract checks. It signs under the verifier the key's signer names, and
 * throws for a private key that doesn't hold the signer's key.
 */
export const signSliceWalletSessionKey = async ({
  leanSphincs: options,
  message,
  privateKey,
  signer
}: {
  leanSphincs?: SliceWalletLeanSphincsOptions
  message: Uint8Array | string
  privateKey: Uint8Array
  /** The key's signer (its `publicKey`), naming its verifier. */
  signer: Hex
}) => {
  const { publicKey, verifier } = readSigner(signer)
  if (bytesToHex(privateKey.subarray(32)) !== publicKey.toLowerCase())
    throw new Error("The private key doesn't hold the signer's key.")
  return bytesToHex(
    await leanSphincs.sign(privateKey, message, { ...options, verifier })
  )
}

/**
 * Whether `signature` is the signer's leanSPHINCS signature of the 32-byte
 * `hash`, under the verifier the signer names, checked by its signer
 * (`leanSphincs.wasm` where given, as Workers need). A verifier Slice doesn't
 * know, or anything malformed, is false.
 */
export const verifySliceWalletSessionSignature = async ({
  hash,
  leanSphincs: options,
  signature,
  signer
}: {
  hash: Hex
  leanSphincs?: Pick<SliceWalletLeanSphincsOptions, "wasm">
  signature: Hex
  signer: Hex
}) => {
  let key: ReturnType<typeof readSigner>
  try {
    key = readSigner(signer)
  } catch {
    return false
  }
  return verifySliceWalletLeanSphincs({
    ...(options === undefined ? {} : { leanSphincs: options }),
    message: hash,
    publicKey: key.publicKey,
    signature,
    verifier: key.verifier
  })
}

/**
 * Whether `signature` proves the key: its signature of the keccak-256 of
 * `message` (text is UTF-8), as `leanSphincs.sign` makes it.
 */
export const verifySliceWalletSessionKeyProof = async ({
  leanSphincs: options,
  message,
  publicKey,
  signature
}: {
  leanSphincs?: Pick<SliceWalletLeanSphincsOptions, "wasm">
  message: Uint8Array | string
  publicKey: Hex
  signature: Hex
}) =>
  isHex(signature, { strict: true }) &&
  verifySliceWalletSessionSignature({
    hash: keccak256(
      typeof message === "string" ? stringToBytes(message) : message
    ),
    ...(options === undefined ? {} : { leanSphincs: options }),
    signature,
    signer: publicKey
  })

/**
 * CosignedSessionSigner's signature: the signer, length first, its
 * signature of the proposal, Slice's co-signature, the deadline and the most
 * the account pays.
 */
export const encodeSliceWalletCosignedSessionSignature = ({
  coSignature,
  maxAccountFee,
  sessionSignature,
  signer,
  validUntil
}: {
  coSignature: Hex
  maxAccountFee: bigint
  sessionSignature: Hex
  signer: Hex
  validUntil: number
}): Hex =>
  concat([
    toHex(size(signer), { size: 2 }),
    signer,
    sessionSignature,
    coSignature,
    toHex(validUntil, { size: 6 }),
    toHex(maxAccountFee, { size: 16 })
  ])

/** `verifier`'s profile; it throws for a verifier Slice doesn't know. */
const profileOf = (verifier: Address) => {
  const profile = getSliceWalletLeanSphincsProfile(verifier)
  if (profile === undefined)
    throw new Error("Slice knows no leanSPHINCS verifier there.")
  return profile
}

/**
 * A stub's parts under `verifier`: nonzero bytes of its signature's size,
 * as a real one's, so an estimate counts its call data, and a signer no one
 * holds and no account installs, so the contract stops before the verifier.
 */
const stubParts = (verifier: Address) => {
  const { keyBytes, signatureBytes } = profileOf(verifier)
  return {
    signature: concat(
      Array.from({ length: Math.ceil(signatureBytes / 32) }, () =>
        keccak256(stringToBytes("Slice co-signed session key stub"))
      )
    ).slice(0, 2 + 2 * signatureBytes) as Hex,
    signer: concat([
      verifier,
      toHex(1n, { size: keyBytes })
    ]).toLowerCase() as Hex
  }
}

/**
 * The stub of a co-signed key under `verifier`, the current deployment's by
 * default: the size of its signature, with a signer no account installs, so
 * the contract stops before the verifier, and nonzero bytes where the
 * signature goes, as a real one's, so an estimate counts its call data. The
 * fee ceiling admits any cost, so the stub reaches the signer's id.
 */
export const getSliceWalletCosignedSessionStubSignature = (
  verifier: Address = sliceWalletOwnerVerifiers.leanSphincs
) => {
  const stub = stubParts(verifier)
  return encodeSliceWalletCosignedSessionSignature({
    coSignature: kernelDummyEcdsaSignature,
    maxAccountFee: maxUint128,
    sessionSignature: stub.signature,
    signer: stub.signer,
    validUntil: 1
  })
}

/**
 * The verification gas a co-signed key's check takes beyond what an estimate
 * with its stub shows, since the stub never reaches the verifier: the check
 * by `verifier`, then 30,000 for the rest, 18,433 measured with
 * LeanSphincsAdapter (`CosignedSessionSigner.t.sol`: 107,313 in all) for
 * Slice's co-signature and the signer's own reads, and a margin.
 */
export const getSliceWalletCosignedSessionVerificationGas = (
  verifier: Address
) => 30_000n + profileOf(verifier).verificationGas

/**
 * The stub of an app grant's key under `verifier`, the size of its
 * WeightedSigner approval: a signer no account installs, so the contract
 * stops before the verifier, and nonzero bytes where the signature goes, so
 * an estimate counts its call data.
 */
export const getSliceWalletAppGrantStubSignature = (verifier: Address) =>
  encodeSliceWalletKeyApproval(stubParts(verifier))

/**
 * The verification gas an app grant key's check takes beyond what an
 * estimate with its stub shows, since the stub never reaches the verifier:
 * the check by `verifier`, then 20,000 for the call that carries its
 * signature, and a margin.
 */
export const getSliceWalletAppGrantVerificationGas = (verifier: Address) =>
  20_000n + profileOf(verifier).verificationGas
