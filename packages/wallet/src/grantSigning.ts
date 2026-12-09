import {
  type Address,
  concat,
  decodeAbiParameters,
  encodeAbiParameters,
  type Hex,
  hashStruct,
  hexToBytes,
  isHex,
  keccak256,
  numberToHex,
  pad,
  size,
  slice,
  stringToHex,
  type TypedDataDefinition
} from "viem"
import { z } from "zod"
import { toKernelTypedDataSign } from "./kernel/signatures"
import { kernelValidationType } from "./protocol/kernel/constants"
import { resolveSliceWalletDeploymentProfile } from "./protocol/kernel/deploymentProfiles"
import {
  encodeKernelPermissionSignature,
  getKernelPermissionInstalls
} from "./protocol/kernel/permission"
import {
  getKernelTypedDataSignTypeHash,
  readKernelTypedDataSignTail
} from "./protocol/kernel/typedDataSign"
import { encodeSliceWalletAppGrantSignerData } from "./protocol/permission"
import {
  readSliceWalletSessionSigner,
  signSliceWalletSessionKey
} from "./protocol/sessionKey"
import type { SliceKernelPermissionData } from "./protocol/types/kernel"
import type { SliceWalletLeanSphincsOptions } from "./protocol/types/leanSphincs"
import {
  encodeSliceWalletKeyApproval,
  encodeSliceWalletTypedData,
  getSliceWalletWeightedDomain,
  readSliceWalletKeyApproval
} from "./protocol/weightedApproval"
import type {
  SliceWalletGrantAudienceScopes,
  SliceWalletGrantLimits
} from "./types/grantPermission"

/*
 * A permission that signs ERC-8395 grants as its account, and nothing else:
 * GrantSignaturePolicy with the audiences and scopes its grants may hold,
 * its limits and its expiry, and WeightedSigner with one leanSPHINCS key. A
 * service account's root is one (`serviceAccount.ts`), an app's sign-in
 * permission beside a Slice ID account's root another (`grantPermission.ts`).
 */

/** GrantSignaturePolicy's install data: (uint48 validUntil, GrantLimits). */
export const grantPolicyParameters = [
  { name: "validUntil", type: "uint48" },
  {
    components: [
      { name: "anyAudience", type: "bool" },
      { name: "audiences", type: "bytes32[]" },
      { name: "anyScope", type: "bool" },
      { name: "scopes", type: "bytes32[]" },
      { name: "maxSessionSeconds", type: "uint64" },
      { name: "maxRequestValiditySeconds", type: "uint32" },
      { name: "maxRemainingDelegations", type: "uint32" }
    ],
    name: "limits",
    type: "tuple"
  }
] as const

/**
 * The policy's slot of a grant signature: abi.encode(bytes32
 * nestedTypeHash, bool replayable, bytes32[11] fields, bytes32[] entries),
 * from which it rebuilds the grant's hash.
 */
const grantSlotParameters = [
  { name: "nestedTypeHash", type: "bytes32" },
  { name: "replayable", type: "bool" },
  { name: "fields", type: "bytes32[11]" },
  { name: "entries", type: "bytes32[]" }
] as const

/** A permission's signature: each policy's slot, then the signer's. */
export const permissionSignaturesParameters = [
  { name: "signatures", type: "bytes[]" }
] as const

/** The ERC-8395 grant type GrantSignaturePolicy rebuilds a grant under. */
const delegationTypes = {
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

const delegationMessageSchema = z.object({
  audienceScopes: z.array(
    z.object({ audience: z.string(), scopes: z.array(z.string()) })
  ),
  delegate: z.string(),
  delegateProfile: z.string(),
  epoch: z.bigint(),
  id: z.custom<Hex>((value) => isHex(value, { strict: true })),
  issuer: z.string(),
  maxRequestValiditySeconds: z.number(),
  parentGrantHash: z.custom<Hex>((value) => isHex(value, { strict: true })),
  remainingDelegations: z.number(),
  requiredComponents: z.array(z.string()),
  validAfter: z.bigint(),
  validUntil: z.bigint()
})

const hashText = (value: string) => keccak256(stringToHex(value))
const word = (value: bigint | number) => numberToHex(value, { size: 32 })

/** Distinct values by hash, in ascending order: the one encoding of a list. */
const hashedSet = (values: readonly string[]) =>
  [...new Set(values.map(hashText))].sort()

/** Whether a list is in its one encoding: strictly ascending. */
export const isAscendingGrantList = (values: readonly Hex[]) =>
  values.every(
    (value, index) =>
      index === 0 || BigInt(value) > BigInt(values[index - 1] ?? "0x0")
  )

/**
 * A grant permission's packages: GrantSignaturePolicy then WeightedSigner,
 * one permission whose id is the first four bytes of the keccak of their
 * install data, so each key, list and expiry has its own (an uninstalled id
 * is retired). Its lists are by hash, each in its one encoding.
 */
export const encodeSliceWalletGrantPermission = ({
  audiences,
  limits,
  scopes,
  signer,
  validUntil
}: {
  audiences: readonly Hex[]
  limits: SliceWalletGrantLimits
  scopes: readonly Hex[]
  /** The leanSPHINCS key's ERC-7913 signer: its verifier, then the key. */
  signer: Hex
  /** When the policy stops signing, in seconds. */
  validUntil: number
}) => {
  if (audiences.length === 0)
    throw new Error("A grant permission names at least one audience.")
  if (
    !Number.isSafeInteger(limits.maxRequestValiditySeconds) ||
    limits.maxRequestValiditySeconds < 1
  )
    throw new Error("A grant permission's request window is at least a second.")
  const { addresses } = resolveSliceWalletDeploymentProfile()
  const policyData = encodeAbiParameters(grantPolicyParameters, [
    validUntil,
    {
      anyAudience: false,
      anyScope: false,
      audiences,
      maxRemainingDelegations: limits.maxRemainingDelegations,
      maxRequestValiditySeconds: limits.maxRequestValiditySeconds,
      maxSessionSeconds: BigInt(limits.maxSessionSeconds),
      scopes
    }
  ])
  const signerData = encodeSliceWalletAppGrantSignerData(signer)
  const id = slice(keccak256(concat([policyData, signerData])), 0, 4)
  const kernel: SliceKernelPermissionData = {
    id,
    policies: [
      {
        address: addresses.grantSignaturePolicy,
        data: policyData,
        kind: "grant-signature"
      }
    ],
    signer: { address: addresses.weightedSigner, data: signerData }
  }
  return {
    /** WeightedSigner's configuration hash, which every approval binds. */
    configurationHash: keccak256(signerData),
    id,
    installs: getKernelPermissionInstalls(kernel),
    /** The permission as Kernel's state reads and uninstalls take it. */
    kernel
  }
}

/** `encodeSliceWalletGrantPermission` for an app's audiences and scopes. */
export const getSliceWalletGrantPermissionPackages = ({
  audienceScopes,
  ...permission
}: Omit<
  Parameters<typeof encodeSliceWalletGrantPermission>[0],
  "audiences" | "scopes"
> & { audienceScopes: SliceWalletGrantAudienceScopes }) =>
  encodeSliceWalletGrantPermission({
    ...permission,
    audiences: hashedSet(audienceScopes.map(({ audience }) => audience)),
    scopes: hashedSet(audienceScopes.flatMap(({ scopes }) => scopes))
  })

/**
 * The words GrantSignaturePolicy rebuilds an ERC-8395 grant's struct hash
 * from: its members but its audiences and scopes, as EIP-712 encodes them,
 * and each Audience as its hash, its scope count and its scopes' hashes.
 * It throws for typed data that isn't a grant, or whose struct hash those
 * words don't give.
 */
const getGrantWords = (typedData: TypedDataDefinition) => {
  if (typedData.primaryType !== "Delegation")
    throw new Error("A grant permission signs only ERC-8395 grants.")
  const grant = delegationMessageSchema.parse(typedData.message)
  const fields = [
    hashText(grant.issuer),
    hashText(grant.delegate),
    grant.id,
    word(grant.epoch),
    word(grant.validAfter),
    word(grant.validUntil),
    word(grant.maxRequestValiditySeconds),
    word(grant.remainingDelegations),
    hashText(grant.delegateProfile),
    keccak256(concat(grant.requiredComponents.map(hashText))),
    grant.parentGrantHash
  ] as const
  const entries = grant.audienceScopes.flatMap(({ audience, scopes }) => [
    hashText(audience),
    word(scopes.length),
    ...scopes.map(hashText)
  ])
  // The words must give the struct hash the account signs.
  if (
    hashStruct({
      data: grant,
      primaryType: "Delegation",
      types: delegationTypes
    }) !==
    hashStruct({
      data: typedData.message,
      primaryType: typedData.primaryType,
      types: typedData.types
    } as Parameters<typeof hashStruct>[0])
  )
    throw new Error("A grant permission signs only ERC-8395 grants.")
  return { entries, fields }
}

/**
 * A grant permission's signature of an ERC-8395 grant as `account`:
 * Kernel's validation type (the root's, or a permission's with its id),
 * GrantSignaturePolicy's slot of the grant and the key's WeightedSigner
 * approval of Kernel's `TypedDataSign` hash, then the tail. Bare: the
 * caller wraps it in ERC-6492 where the account needs a preparation.
 */
export const signSliceWalletGrant = async ({
  account,
  chainId,
  leanSphincs,
  permission,
  privateKey,
  signer,
  typedData,
  validation
}: {
  account: Address
  chainId: number
  leanSphincs?: SliceWalletLeanSphincsOptions
  permission: { configurationHash: Hex; id: Hex }
  /** The leanSPHINCS private key: its seed, then its key. */
  privateKey: Uint8Array
  signer: Hex
  typedData: TypedDataDefinition
  /** The account's root, or a permission beside it. */
  validation: "root" | "permission"
}): Promise<Hex> => {
  const { entries, fields } = getGrantWords(typedData)
  const { hash, tail } = toKernelTypedDataSign(typedData, account, chainId)
  const read = readKernelTypedDataSignTail(tail)
  if (read === null) throw new Error("Kernel's typed data tail is invalid.")
  const approval = await signSliceWalletSessionKey({
    ...(leanSphincs === undefined ? {} : { leanSphincs }),
    signer,
    message: hexToBytes(
      encodeSliceWalletTypedData({
        domain: getSliceWalletWeightedDomain({
          module: "WeightedSigner",
          verifyingContract:
            resolveSliceWalletDeploymentProfile().addresses.weightedSigner
        }),
        message: {
          configurationHash: permission.configurationHash,
          hash,
          id: pad(permission.id, { dir: "right", size: 32 })
        },
        primaryType: "WeightedMessage",
        types: {
          WeightedMessage: [
            { name: "id", type: "bytes32" },
            { name: "hash", type: "bytes32" },
            { name: "configurationHash", type: "bytes32" }
          ]
        }
      })
    ),
    privateKey
  })
  return concat([
    validation === "root"
      ? numberToHex(kernelValidationType.root, { size: 1 })
      : concat([
          numberToHex(kernelValidationType.permission, { size: 1 }),
          permission.id
        ]),
    encodeKernelPermissionSignature({
      policySignatures: [
        encodeAbiParameters(grantSlotParameters, [
          getKernelTypedDataSignTypeHash(read),
          false,
          fields,
          entries
        ])
      ],
      signerSignature: encodeSliceWalletKeyApproval({
        signature: approval,
        signer
      })
    }),
    tail
  ])
}

/**
 * A grant permission's signature in its one encoding, or null: Kernel's
 * root type, or a permission's type and id, then the policy's slot and one
 * key's approval, then a `TypedDataSign` tail. The permission's id (null
 * for the root) and its approval's signer, a leanSPHINCS key's. It throws
 * for bytes that don't decode.
 */
export const readSliceWalletGrantSignature = (signature: Hex) => {
  const tail = readKernelTypedDataSignTail(signature)
  if (tail === null || size(tail.signature) < 1) return null
  const type = Number(slice(tail.signature, 0, 1))
  if (
    type !== kernelValidationType.root &&
    (type !== kernelValidationType.permission || size(tail.signature) < 5)
  )
    return null
  const permissionId =
    type === kernelValidationType.root ? null : slice(tail.signature, 1, 5)
  const body = slice(tail.signature, permissionId === null ? 1 : 5)
  const [parts] = decodeAbiParameters(permissionSignaturesParameters, body)
  const [slot, approval] = parts
  if (
    parts.length !== 2 ||
    slot === undefined ||
    approval === undefined ||
    encodeKernelPermissionSignature({
      policySignatures: [slot],
      signerSignature: approval
    }) !== body
  )
    return null
  const [nestedTypeHash, replayable, fields, entries] = decodeAbiParameters(
    grantSlotParameters,
    slot
  )
  if (
    encodeAbiParameters(grantSlotParameters, [
      nestedTypeHash,
      replayable,
      fields,
      entries
    ]) !== slot
  )
    return null
  const { signer } = readSliceWalletKeyApproval(approval)
  readSliceWalletSessionSigner(signer)
  return {
    permissionId:
      permissionId === null ? null : (permissionId.toLowerCase() as Hex),
    signer: signer.toLowerCase() as Hex
  }
}
