import {
  type Address,
  bytesToBigInt,
  bytesToHex,
  concat,
  decodeAbiParameters,
  type Hex,
  hashTypedData,
  hexToBytes,
  keccak256,
  pad,
  slice,
  toHex
} from "viem"
import { sliceKernelCosignedSessionSignerAddress } from "./execution/utils/sliceKernelAddresses"
import { encodeSliceWalletTypedData } from "./weightedApproval"

const p256Order =
  0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551n
const p256HalfOrder = p256Order / 2n

const webAuthnAssertionParameters = [
  { name: "authenticatorData", type: "bytes" },
  { name: "clientDataJSON", type: "string" },
  { name: "responseTypeLocation", type: "uint256" },
  { name: "r", type: "uint256" },
  { name: "s", type: "uint256" },
  { name: "usePrecompiled", type: "bool" }
] as const

export const decodeSliceWalletWebAuthnAssertion = (signature: Hex) => {
  const [
    authenticatorData,
    clientDataJSON,
    responseTypeLocation,
    r,
    s,
    usePrecompiled
  ] = decodeAbiParameters(webAuthnAssertionParameters, signature)
  return {
    authenticatorData,
    clientDataJSON,
    r,
    responseTypeLocation,
    s,
    usePrecompiled
  }
}

const normalizeP256Scalars = (r: bigint, rawS: bigint) => {
  if (r === 0n || r >= p256Order || rawS === 0n || rawS >= p256Order) {
    throw new Error("Invalid P-256 signature scalar.")
  }
  return {
    r,
    s: rawS > p256HalfOrder ? p256Order - rawS : rawS
  }
}

export const getSliceWalletP256SignerId = (publicKey: Hex): Address => {
  const bytes = hexToBytes(publicKey)
  if (bytes.length !== 65 || bytes[0] !== 4) {
    throw new Error("Expected an uncompressed P-256 public key.")
  }
  return slice(keccak256(bytesToHex(bytes.slice(1))), 12) as Address
}

export const normalizeSliceWalletP256Signature = (
  signature: ArrayBuffer
): Hex => {
  const bytes = new Uint8Array(signature)
  if (bytes.length !== 64) {
    throw new Error("Expected a 64-byte P-256 signature.")
  }

  const { r, s } = normalizeP256Scalars(
    bytesToBigInt(bytes.slice(0, 32)),
    bytesToBigInt(bytes.slice(32))
  )
  return concat([toHex(r, { size: 32 }), toHex(s, { size: 32 })])
}

const sessionProposalTypes = {
  Proposal: [
    { name: "account", type: "address" },
    { name: "id", type: "bytes32" },
    { name: "callData", type: "bytes" },
    { name: "nonce", type: "uint256" },
    { name: "validUntil", type: "uint48" },
    { name: "maxAccountFee", type: "uint128" }
  ]
} as const

const sessionCoSignTypes = {
  CoSign: [
    { name: "userOperationHash", type: "bytes32" },
    { name: "validUntil", type: "uint48" }
  ]
} as const

const sessionDomain = (chainId: number) => ({
  chainId,
  name: "CosignedSessionSigner",
  verifyingContract: sliceKernelCosignedSessionSignerAddress,
  version: "0.0.1"
})

type SessionProposal = {
  account: Address
  callData: Hex
  chainId: number
  /** The most the account pays for the operation (`getSliceWalletAccountPaidMaxFee`). */
  maxAccountFee: bigint
  nonce: bigint
  permissionId: Hex
  validUntil: number
}

/** A co-signed key's proposal as EIP-712 types it. */
const sessionProposalTypedData = ({
  account,
  callData,
  chainId,
  maxAccountFee,
  nonce,
  permissionId,
  validUntil
}: SessionProposal) =>
  ({
    domain: sessionDomain(chainId),
    message: {
      account,
      callData,
      id: pad(permissionId, { dir: "right", size: 32 }),
      maxAccountFee,
      nonce,
      validUntil
    },
    primaryType: "Proposal",
    types: sessionProposalTypes
  }) as const

/**
 * A co-signed key's proposal as EIP-712 encodes it, `0x1901`, the domain's
 * hash and the proposal's: its keccak-256 is the hash the key signs, which
 * `leanSphincs.sign` signs given these bytes.
 */
export const encodeSliceWalletSessionProposal = (proposal: SessionProposal) =>
  encodeSliceWalletTypedData(sessionProposalTypedData(proposal))

export const hashSliceWalletSessionProposal = (proposal: SessionProposal) =>
  hashTypedData(sessionProposalTypedData(proposal))

export const hashSliceWalletSessionCoSign = ({
  chainId,
  userOperationHash,
  validUntil
}: {
  chainId: number
  userOperationHash: Hex
  validUntil: number
}) =>
  hashTypedData({
    domain: sessionDomain(chainId),
    message: { userOperationHash, validUntil },
    primaryType: "CoSign",
    types: sessionCoSignTypes
  })

export const normalizeSliceWalletP256Scalars = normalizeP256Scalars

/**
 * Whether `r` and `s` are a P-256 signature's scalars in the form the
 * wallet's modules take: both in range, `s` in the low half.
 */
export const isSliceWalletP256LowSSignature = (r: bigint, s: bigint) =>
  r > 0n && r < p256Order && s > 0n && s <= p256HalfOrder

/** An uncompressed P-256 public key's coordinates. */
export const parseSliceWalletUncompressedPublicKey = (publicKey: Hex) => {
  const bytes = hexToBytes(publicKey)
  if (bytes.length !== 65 || bytes[0] !== 4) {
    throw new Error("Expected an uncompressed P-256 public key.")
  }
  return {
    x: bytesToBigInt(bytes.slice(1, 33)),
    y: bytesToBigInt(bytes.slice(33, 65))
  }
}
