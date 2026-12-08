import {
  bytesToHex,
  concat,
  type Hex,
  isAddressEqual,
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
  sliceWalletLeanSphincsKeyBytes,
  sliceWalletLeanSphincsSignatureBytes,
  verifySliceWalletLeanSphincs
} from "./leanSphincs"
import { leanSphincs } from "./leanSphincsUtils"
import { getSliceWalletSignerId, sliceWalletOwnerVerifiers } from "./ownerKey"
import type { SliceWalletLeanSphincsOptions } from "./types/leanSphincs"
import { encodeSliceWalletKeyApproval } from "./weightedApproval"

/*
 * A checkout, store-management or app grant key is one leanSPHINCS key,
 * which CosignedSessionSigner or WeightedSigner names as an ERC-7913 signer:
 * the leanSPHINCS verifier's address, then the 32-byte key. Its id is the
 * low 20 bytes of the signer's keccak (`getSliceWalletSignerId`), as the
 * contracts'. For the chain a co-signed key signs each operation's proposal
 * hash, and an app grant's key its WeightedSigner approval; for Slice's API
 * and the registry, the keccak-256 of the message a proof covers.
 */

const signerBytes = 20 + sliceWalletLeanSphincsKeyBytes

/** Matches a session key's signer: a verifier's address, then its 32-byte key. */
export const sliceWalletSessionSignerPattern = /^0x[0-9a-fA-F]{104}$/

/** A session key's signer from its leanSPHINCS key, under the manifest's verifier; lowercase. */
export const encodeSliceWalletSessionSigner = (publicKey: Hex) => {
  if (size(publicKey) !== sliceWalletLeanSphincsKeyBytes)
    throw new Error("A leanSPHINCS key is 32 bytes.")
  return concat([
    sliceWalletOwnerVerifiers.leanSphincs,
    publicKey
  ]).toLowerCase() as Hex
}

/** A session key's leanSPHINCS key, from its signer under the manifest's verifier. */
export const readSliceWalletSessionSigner = (signer: Hex) => {
  if (
    !sliceWalletSessionSignerPattern.test(signer) ||
    !isAddressEqual(slice(signer, 0, 20), sliceWalletOwnerVerifiers.leanSphincs)
  )
    throw new Error("A session key is a leanSPHINCS key under its verifier.")
  return slice(signer, 20)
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
 * contract checks.
 */
export const signSliceWalletSessionKey = async ({
  leanSphincs: options,
  message,
  privateKey
}: {
  leanSphincs?: SliceWalletLeanSphincsOptions
  message: Uint8Array | string
  privateKey: Uint8Array
}) => bytesToHex(await leanSphincs.sign(privateKey, message, options))

/**
 * Whether `signature` is the signer's leanSPHINCS signature of the 32-byte
 * `hash`. A signer under any other verifier, or anything malformed, is false.
 */
export const verifySliceWalletSessionSignature = ({
  hash,
  signature,
  signer
}: {
  hash: Hex
  signature: Hex
  signer: Hex
}) => {
  let publicKey: Hex
  try {
    publicKey = readSliceWalletSessionSigner(signer)
  } catch {
    return false
  }
  return verifySliceWalletLeanSphincs({ message: hash, publicKey, signature })
}

/**
 * Whether `signature` proves the key: its signature of the keccak-256 of
 * `message` (text is UTF-8), as `leanSphincs.sign` makes it.
 */
export const verifySliceWalletSessionKeyProof = async ({
  message,
  publicKey,
  signature
}: {
  message: Uint8Array | string
  publicKey: Hex
  signature: Hex
}) =>
  isHex(signature, { strict: true }) &&
  verifySliceWalletSessionSignature({
    hash: keccak256(
      typeof message === "string" ? stringToBytes(message) : message
    ),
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

/**
 * A stub's leanSPHINCS signature: nonzero bytes, as a real one's, so an
 * estimate counts its call data.
 */
const stubLeanSphincsSignature = concat(
  Array.from(
    { length: Math.ceil(sliceWalletLeanSphincsSignatureBytes / 32) },
    () => keccak256(stringToBytes("Slice co-signed session key stub"))
  )
).slice(0, 2 + 2 * sliceWalletLeanSphincsSignatureBytes) as Hex

/** A stub's signer, which no key installs: the contract stops before its verifier. */
const stubSigner = toHex(1n, { size: signerBytes })

/**
 * A co-signed key's stub, the size of its signature: a signer no key
 * installs, so the contract stops before its verifier, and nonzero bytes
 * where the signature goes, as a real one's, so an estimate counts its call
 * data. The fee ceiling admits any cost, so the stub reaches the signer's id.
 */
export const sliceWalletCosignedSessionStubSignature =
  encodeSliceWalletCosignedSessionSignature({
    coSignature: kernelDummyEcdsaSignature,
    maxAccountFee: maxUint128,
    sessionSignature: stubLeanSphincsSignature,
    signer: stubSigner,
    validUntil: 1
  })

/**
 * The verification gas a co-signed key's check takes beyond what an estimate
 * with its stub shows, since the stub never reaches the verifier: 156,058
 * measured with LeanSphincsVerifier (`CosignedSessionSigner.t.sol`), its
 * leanSPHINCS check and Slice's co-signature, and a margin.
 */
export const sliceWalletCosignedSessionVerificationGas = 170_000n

/**
 * An app grant key's stub, the size of its WeightedSigner approval: a signer
 * no key installs, so the contract stops before its verifier, and nonzero
 * bytes where the signature goes, so an estimate counts its call data.
 */
export const sliceWalletAppGrantStubSignature = encodeSliceWalletKeyApproval({
  signature: stubLeanSphincsSignature,
  signer: stubSigner
})

/**
 * The verification gas an app grant key's check takes beyond what an
 * estimate with its stub shows, since the stub never reaches the verifier:
 * 137,030 measured for LeanSphincsVerifier's check
 * (`LeanSphincsVerifier.t.sol`), the call that carries its signature, and a
 * margin.
 */
export const sliceWalletAppGrantVerificationGas = 160_000n
