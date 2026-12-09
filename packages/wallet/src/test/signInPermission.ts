import {
  concat,
  type Hex,
  keccak256,
  numberToHex,
  size,
  slice,
  stringToHex,
  toHex,
  zeroHash
} from "viem"
import { anvil } from "viem/chains"
import { sliceWalletKernelAddresses } from "../protocol/constants"
import { sliceWalletLeanSphincsCurrentVerifier as verifier } from "../protocol/leanSphincs"
import { generateSliceWalletSessionKey } from "../protocol/sessionKey"
import { testOwnerKey } from "../protocol/test/testOwnerKey"
import { getSliceWalletAccountCreation } from "../rotation/creation"
import {
  createSliceWalletSignInPermissionSigner,
  getSliceWalletSignInPermission,
  getSliceWalletSignInPermissionPreparation
} from "../signInPermission"
import { grantTypes } from "./serviceAccountGrant"

/*
 * An app's sign-in permission beside a Slice ID account's root, and a grant
 * it signs, shared by its tests.
 */

export const chainId = anvil.id
export const validUntil = 1_800_000_000 + 30 * 86_400
export const limits = {
  maxRemainingDelegations: 0,
  maxRequestValiditySeconds: 60,
  maxSessionSeconds: 7 * 86_400
}
export const audienceScopes = [
  { audience: "https://api.app.example", scopes: ["base", "orders:write"] }
]

/** A Slice ID account created from a passkey with coordinates 3 and 4. */
export const passkey = `0x04${"00".repeat(31)}03${"00".repeat(31)}04` as const
export const creation = getSliceWalletAccountCreation({
  chainId,
  credential: {
    credentialIdHash: `0x${"aa".repeat(32)}`,
    publicKey: testOwnerKey(passkey)
  },
  index: 0n
})
export const account = creation.account

/**
 * The root's approval of an install, as Kernel's `installModule` takes it:
 * one packed passkey approval, signed by no one (the chain checks it).
 */
export const approval = (() => {
  const signature = concat([
    toHex(9n, { size: 32 }),
    toHex(10n, { size: 32 }),
    numberToHex(37, { size: 2 }),
    `0x${"cc".repeat(37)}`,
    stringToHex(',"origin":"https://id.slice.so","crossOrigin":false}')
  ])
  return concat([
    "0x01",
    numberToHex(84, { size: 2 }),
    sliceWalletKernelAddresses.p256KeyVerifier.toLowerCase() as Hex,
    slice(passkey, 1, 65),
    numberToHex(size(signature), { size: 2 }),
    signature
  ])
})()

/** An ERC-8395 grant the app's key signs as the account. */
export const grant = {
  domain: {
    chainId,
    name: "ERC-8128 Delegation",
    verifyingContract: "0xb834E10D8CD7B7dC0b1CA71fe8522262591eEFB0",
    version: "1"
  },
  message: {
    audienceScopes: [
      { audience: "https://api.app.example", scopes: ["orders:write"] }
    ],
    delegate:
      "urn:ietf:params:oauth:jwk-thumbprint:sha-256:0000000000000000000000000000000000000000000",
    delegateProfile: "ML-DSA-44",
    epoch: 0n,
    id: keccak256("0x01"),
    issuer: `eip155:${chainId}:${account}`,
    maxRequestValiditySeconds: 60,
    parentGrantHash: zeroHash,
    remainingDelegations: 0,
    requiredComponents: ["@method", "@authority"],
    validAfter: 1_800_000_000n,
    validUntil: 1_800_000_000n + 7n * 86_400n
  },
  primaryType: "Delegation",
  types: grantTypes
} as const

export const signerFor = async () => {
  const key = await generateSliceWalletSessionKey()
  const permission = getSliceWalletSignInPermission({
    audienceScopes,
    limits,
    signer: key.publicKey,
    validUntil
  })
  const preparation = getSliceWalletSignInPermissionPreparation({
    approval,
    chainId,
    creation,
    permission
  })
  return {
    key,
    preparation,
    signer: createSliceWalletSignInPermissionSigner({
      account,
      audienceScopes,
      chainId,
      limits,
      preparation,
      privateKey: key.privateKey,
      validUntil,
      verifier
    })
  }
}
