import {
  type Address,
  getAddress,
  keccak256,
  stringToHex,
  zeroHash
} from "viem"
import { anvil } from "viem/chains"

/*
 * A service account's lists, its parent and an ERC-8395 grant it signs,
 * shared by its tests.
 */

export const serviceAccountChainId = anvil.id
export const serviceAccountParent = getAddress(
  "0x00000000000000000000000000000000000a11ce"
)
export const serviceAccountLimits = {
  maxRemainingDelegations: 3,
  maxRequestValiditySeconds: 60,
  maxSessionSeconds: 30 * 24 * 60 * 60
}
export const serviceAccountAudienceScopes = [
  { audience: "https://id-registry.slice.so", scopes: ["id:session:manage"] },
  { audience: "https://api.slice.so", scopes: ["base", "id:session:manage"] }
]
export const hashGrantText = (value: string) => keccak256(stringToHex(value))
export const grantTypes = {
  AudienceScope: [
    { name: "audience", type: "string" },
    { name: "scopes", type: "string[]" }
  ],
  Delegation: [
    { name: "issuer", type: "string" },
    { name: "delegate", type: "string" },
    { name: "audienceScopes", type: "AudienceScope[]" },
    { name: "id", type: "bytes32" },
    { name: "epoch", type: "uint64" },
    { name: "validAfter", type: "uint64" },
    { name: "validUntil", type: "uint64" },
    { name: "maxRequestValiditySeconds", type: "uint32" },
    { name: "remainingDelegations", type: "uint32" },
    { name: "delegateProfile", type: "string" },
    { name: "requiredComponents", type: "string[]" },
    { name: "parentGrantHash", type: "bytes32" }
  ]
} as const
export const grantDomain = {
  chainId: serviceAccountChainId,
  name: "ERC-8128 Delegation",
  verifyingContract: "0xb834E10D8CD7B7dC0b1CA71fe8522262591eEFB0",
  version: "1"
} as const

/** An ERC-8395 grant's typed data, as `@slicekit/erc8128` gives it. */
export const serviceAccountGrant = (account: Address) =>
  ({
    domain: grantDomain,
    message: {
      audienceScopes: [
        { audience: "https://api.slice.so", scopes: ["base"] },
        {
          audience: "https://id-registry.slice.so",
          scopes: ["id:session:manage"]
        }
      ],
      delegate:
        "urn:ietf:params:oauth:jwk-thumbprint:sha-256:0000000000000000000000000000000000000000000",
      delegateProfile: "ML-DSA-44",
      epoch: 0n,
      id: keccak256("0x01"),
      issuer: `eip155:${serviceAccountChainId}:${account}`,
      maxRequestValiditySeconds: 60,
      parentGrantHash: zeroHash,
      remainingDelegations: 0,
      requiredComponents: ["@method", "@authority"],
      validAfter: 1_800_000_000n,
      validUntil: 1_800_000_000n + 30n * 86_400n
    },
    primaryType: "Delegation",
    types: grantTypes
  }) as const
