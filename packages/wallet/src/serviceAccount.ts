import { parentExecutorAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  bytesToHex,
  concat,
  decodeAbiParameters,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex,
  hashStruct,
  hexToBytes,
  isAddressEqual,
  isHex,
  keccak256,
  maxUint48,
  numberToHex,
  pad,
  parseAbi,
  size,
  slice,
  stringToHex,
  type TypedDataDefinition,
  zeroHash
} from "viem"
import { z } from "zod"
import { serializeKernelErc6492Signature } from "./kernel/erc6492Bootstrap"
import { toKernelTypedDataSign } from "./kernel/signatures"
import { readSliceWalletAccountSignature } from "./protocol/accountSignature"
import {
  kernelModuleType,
  kernelSingleExecutionMode,
  kernelValidationType
} from "./protocol/kernel/constants"
import {
  resolveSliceWalletDeployment,
  resolveSliceWalletDeploymentProfile
} from "./protocol/kernel/deploymentProfiles"
import {
  getKernelFactoryArgs,
  predictKernelAddress
} from "./protocol/kernel/factory"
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
  encodeSliceWalletSessionSigner,
  readSliceWalletSessionSigner,
  signSliceWalletSessionKey
} from "./protocol/sessionKey"
import type { SliceKernelInstall } from "./protocol/types/kernel"
import type { SliceWalletLeanSphincsOptions } from "./protocol/types/leanSphincs"
import {
  encodeSliceWalletKeyApproval,
  encodeSliceWalletTypedData,
  getSliceWalletWeightedDomain,
  readSliceWalletKeyApproval
} from "./protocol/weightedApproval"
import { encodeSliceWalletRootInstallData } from "./protocol/weightedRoot"

/*
 * A service account: the account a server signs as, one of Slice's Workers
 * or an app's own, which a Slice ID account (its parent) provisions.
 * Slice's factory creates it at index 0, and it stays undeployed until its
 * parent changes it. Its creation holds:
 *
 * - its root, a grant root: WeightedSigner with the server's leanSPHINCS
 *   key alone, under GrantSignaturePolicy with the audiences and scopes its
 *   app uses and the grant limits it is given, with no expiry. The policy
 *   refuses every operation, so the root only signs ERC-8395 grants as the
 *   account (ERC-1271): neither the key nor anyone else executes or changes
 *   the account through it;
 * - ParentExecutor(parent, 0): once deployed, the parent's owners act as
 *   the account, to replace its root or retire it. The link proves nothing
 *   of the parent's consent: anyone can name any parent.
 *
 * Its address is a function of the parent, the key and the lists. Its
 * grants are signed inside ERC-6492 with its creation while it has no code,
 * and plainly once it has.
 */

/** The audiences and scopes a service account's grants may hold. */
type AudienceScopes = readonly {
  audience: string
  scopes: readonly string[]
}[]

/** The bounds a grant root holds every grant to, beside its lists. */
type GrantRootLimits = {
  /** The longest a grant may last, in seconds. */
  maxSessionSeconds: number
  /** The longest a request under a grant may stay valid, at least 1. */
  maxRequestValiditySeconds: number
  /** How many links a grant may add below it. */
  maxRemainingDelegations: number
}

/** A grant root as the chain holds it: its lists by hash, sorted. */
type GrantRootConfiguration = {
  audiences: readonly Hex[]
  limits: GrantRootLimits
  scopes: readonly Hex[]
  /** The leanSPHINCS key's ERC-7913 signer: its verifier, then the key. */
  signer: Hex
}

/**
 * The leanSPHINCS key a retired service account's root names: a constant
 * nobody holds a secret for, so nothing signs as the account again.
 */
export const sliceWalletRetiredServiceAccountKey = keccak256(
  stringToHex("Slice service account root: no secret")
)

/** GrantSignaturePolicy's install data: (uint48 validUntil, GrantLimits). */
const grantRootPolicyParameters = [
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

const parentLinkParameters = [
  { name: "parent", type: "address" },
  { name: "generation", type: "uint256" }
] as const

const permissionRootUninstallParameters = [
  { name: "uninstallData", type: "bytes[]" }
] as const

const kernelSetRootAbi = parseAbi([
  "function setRoot((uint256 moduleType, address module, bytes moduleData, bytes internalData)[] packages, bool replace, bytes data)"
])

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

const isAscending = (values: readonly Hex[]) =>
  values.every(
    (value, index) =>
      index === 0 || BigInt(value) > BigInt(values[index - 1] ?? "0x0")
  )

const rootSignaturePrefix = numberToHex(kernelValidationType.root, { size: 1 })

/**
 * A grant root's packages for its configuration: GrantSignaturePolicy then
 * WeightedSigner, installed as one permission whose id is the first four
 * bytes of the keccak of their install data, so each key and list has its
 * own (an uninstalled id is retired).
 */
const encodeGrantRoot = ({
  audiences,
  limits,
  scopes,
  signer
}: GrantRootConfiguration) => {
  if (audiences.length === 0)
    throw new Error("A grant root names at least one audience.")
  if (
    !Number.isSafeInteger(limits.maxRequestValiditySeconds) ||
    limits.maxRequestValiditySeconds < 1
  )
    throw new Error("A grant root's request window is at least a second.")
  const { addresses } = resolveSliceWalletDeploymentProfile()
  const policyData = encodeAbiParameters(grantRootPolicyParameters, [
    Number(maxUint48),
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
  return {
    /** WeightedSigner's configuration hash, which every approval binds. */
    configurationHash: keccak256(signerData),
    id,
    installs: getKernelPermissionInstalls({
      id,
      policies: [
        {
          address: addresses.grantSignaturePolicy,
          data: policyData,
          kind: "grant-signature"
        }
      ],
      signer: { address: addresses.weightedSigner, data: signerData }
    })
  }
}

/**
 * The grant root a key's grants are signed under, for an app's audiences
 * and scopes (each list's distinct hashes, in ascending order) and the
 * grant limits: its packages, its permission id and its configuration hash.
 */
export const getSliceWalletGrantRoot = ({
  audienceScopes,
  limits,
  signer
}: {
  audienceScopes: AudienceScopes
  limits: GrantRootLimits
  /** The leanSPHINCS key's ERC-7913 signer. */
  signer: Hex
}) =>
  encodeGrantRoot({
    audiences: hashedSet(audienceScopes.map(({ audience }) => audience)),
    limits,
    scopes: hashedSet(audienceScopes.flatMap(({ scopes }) => scopes)),
    signer
  })

/** A creation's packages: the grant root, then the parent's link. */
const getCreationPackages = (
  root: ReturnType<typeof encodeGrantRoot>,
  parent: Address
): readonly SliceKernelInstall[] => [
  ...root.installs,
  {
    internalData: "0x",
    module: resolveSliceWalletDeploymentProfile().addresses.parentExecutor,
    moduleData: encodeAbiParameters(parentLinkParameters, [parent, 0n]),
    moduleType: kernelModuleType.executor
  }
]

const getCreation = (
  root: ReturnType<typeof encodeGrantRoot>,
  parent: Address
) => {
  const { addresses } = resolveSliceWalletDeploymentProfile()
  const packages = getCreationPackages(root, parent)
  return {
    account: predictKernelAddress({
      factory: addresses.factory,
      implementation: addresses.implementation,
      nonce: 0n,
      packages
    }),
    ...getKernelFactoryArgs({
      factory: addresses.factory,
      nonce: 0n,
      packages
    }),
    root
  }
}

/**
 * The service account `parent` provisions for a leanSPHINCS key and an
 * app's lists: its address, the KernelFactory call that creates it, and
 * its grant root.
 */
export const getSliceWalletServiceAccount = ({
  parent,
  ...root
}: Parameters<typeof getSliceWalletGrantRoot>[0] & {
  /** The Slice ID account that provisions it. */
  parent: Address
}) => getCreation(getSliceWalletGrantRoot(root), parent)

/**
 * The words GrantSignaturePolicy rebuilds an ERC-8395 grant's struct hash
 * from: its members but its audiences and scopes, as EIP-712 encodes them,
 * and each Audience as its hash, its scope count and its scopes' hashes.
 * It throws for typed data that isn't a grant, or whose struct hash those
 * words don't give.
 */
const getGrantWords = (typedData: TypedDataDefinition) => {
  if (typedData.primaryType !== "Delegation")
    throw new Error("A service account signs only ERC-8395 grants.")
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
    throw new Error("A service account signs only ERC-8395 grants.")
  return { entries, fields }
}

/**
 * The account a service account key signs as, and its signature of an
 * ERC-8395 grant as the account's root: GrantSignaturePolicy's slot of the
 * grant and the key's WeightedSigner approval of Kernel's `TypedDataSign`
 * hash. The account is its creation's, under `parent`, or `account` once
 * its parent replaced its key, which deployed it. A creation's grants are
 * wrapped in ERC-6492 with it until `deployed` says the account has code.
 */
export const createSliceWalletServiceAccount = ({
  audienceScopes,
  chainId,
  leanSphincs,
  limits,
  privateKey,
  ...location
}: {
  audienceScopes: AudienceScopes
  /** The chain the account's grants are signed on, Ethereum's for Slice ID. */
  chainId: number
  leanSphincs?: SliceWalletLeanSphincsOptions
  limits: GrantRootLimits
  /** The leanSPHINCS private key: its seed, then its key. */
  privateKey: Uint8Array
} & ({ parent: Address } | { account: Address })) => {
  const signer = encodeSliceWalletSessionSigner(
    bytesToHex(privateKey.subarray(32))
  )
  const root = getSliceWalletGrantRoot({ audienceScopes, limits, signer })
  const creation =
    "parent" in location ? getCreation(root, location.parent) : null
  const account =
    creation?.account ?? ("account" in location ? location.account : undefined)
  if (account === undefined)
    throw new Error("A service account has an address.")
  const deployment = resolveSliceWalletDeployment({ chainId })
  return {
    account,
    /** The KernelFactory call that creates the account; null for an address. */
    creation:
      creation === null
        ? null
        : { factory: creation.factory, factoryData: creation.factoryData },
    root,
    signer,
    signTypedData: async (
      typedData: TypedDataDefinition,
      { deployed = false }: { deployed?: boolean } = {}
    ): Promise<Hex> => {
      const { entries, fields } = getGrantWords(typedData)
      const { hash, tail } = toKernelTypedDataSign(typedData, account, chainId)
      const read = readKernelTypedDataSignTail(tail)
      if (read === null) throw new Error("Kernel's typed data tail is invalid.")
      const approval = await signSliceWalletSessionKey({
        ...(leanSphincs === undefined ? {} : { leanSphincs }),
        message: hexToBytes(
          encodeSliceWalletTypedData({
            domain: getSliceWalletWeightedDomain({
              module: "WeightedSigner",
              verifyingContract:
                resolveSliceWalletDeploymentProfile().addresses.weightedSigner
            }),
            message: {
              configurationHash: root.configurationHash,
              hash,
              id: pad(root.id, { dir: "right", size: 32 })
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
      const signature = concat([
        rootSignaturePrefix,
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
      return creation === null || deployed
        ? signature
        : serializeKernelErc6492Signature({
            ...(deployment.erc6492BootstrapFactory === undefined
              ? {}
              : { bootstrapFactory: deployment.erc6492BootstrapFactory }),
            factory: creation.factory,
            factoryData: creation.factoryData,
            kernelFactory: deployment.factory,
            signature
          })
    }
  }
}

/**
 * A grant root's signature in its one encoding, or null: Kernel's root
 * type, then the policy's slot and one key's approval, then a
 * `TypedDataSign` tail. Its approval's signer, a leanSPHINCS key's.
 */
const readGrantRootSignature = (signature: Hex) => {
  const tail = readKernelTypedDataSignTail(signature)
  if (
    tail === null ||
    size(tail.signature) < 1 ||
    slice(tail.signature, 0, 1) !== rootSignaturePrefix
  )
    return null
  const body = slice(tail.signature, 1)
  const [parts] = decodeAbiParameters(permissionRootUninstallParameters, body)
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
  return { signer: signer.toLowerCase() as Hex }
}

/** A creation's grant root and link, exactly as Slice writes them, or null. */
const readCreation = (
  packages: readonly SliceKernelInstall[],
  signer: Hex,
  limits: GrantRootLimits
) => {
  const [policy, , link] = packages
  if (packages.length !== 3 || policy === undefined || link === undefined)
    return null
  const [validUntil, decoded] = decodeAbiParameters(
    grantRootPolicyParameters,
    slice(policy.moduleData, 32)
  )
  const [parent] = decodeAbiParameters(parentLinkParameters, link.moduleData)
  if (
    BigInt(validUntil) !== maxUint48 ||
    decoded.anyAudience ||
    decoded.anyScope ||
    !isAscending(decoded.audiences) ||
    !isAscending(decoded.scopes)
  )
    return null
  const root = encodeGrantRoot({
    audiences: decoded.audiences,
    limits,
    scopes: decoded.scopes,
    signer
  })
  const expected = getCreationPackages(root, parent)
  const same = (left: SliceKernelInstall, right: SliceKernelInstall) =>
    left.moduleType === right.moduleType &&
    isAddressEqual(left.module, right.module) &&
    left.moduleData.toLowerCase() === right.moduleData.toLowerCase() &&
    left.internalData.toLowerCase() === right.internalData.toLowerCase()
  return expected.every((install, index) => {
    const given = packages[index]
    return given !== undefined && same(install, given)
  })
    ? {
        audiences: [...decoded.audiences],
        parent,
        permissionId: root.id,
        scopes: [...decoded.scopes]
      }
    : null
}

/**
 * A service account's signature of a grant, read from the signature alone:
 * the account's grant root signature, bare (a deployed account's) or in an
 * ERC-6492 wrapper whose preparation is exactly the account's creation by
 * Slice's factory at index 0 (`getSliceWalletServiceAccount`, under
 * `limits`, signed by the key it names). Its creation's parent, lists and
 * permission id, or null for a bare signature. Null for anything else.
 *
 * Every part is taken in its one encoding only. The answer says what the
 * bytes are, not that the signature is valid: the chain checks it.
 */
export const parseSliceWalletServiceAccountSignature = ({
  account,
  limits,
  signature
}: {
  account: Address
  limits: GrantRootLimits
  signature?: unknown
}) => {
  const read = readSliceWalletAccountSignature({ account, signature })
  if (read === null) return null
  try {
    const root = readGrantRootSignature(read.signature)
    if (root === null) return null
    if (read.creation === null)
      return { creation: null, signature: read.signature, signer: root.signer }
    if (read.creation.index !== 0n) return null
    const creation = readCreation(read.creation.packages, root.signer, limits)
    return creation === null
      ? null
      : { creation, signature: read.signature, signer: root.signer }
  } catch {
    return null
  }
}

/** The data that uninstalls a grant root as the root: each module's id. */
const encodeGrantRootUninstall = (permissionId: Hex) => {
  const id = pad(permissionId, { dir: "right", size: 32 })
  return encodeAbiParameters(permissionRootUninstallParameters, [[id, id]])
}

/**
 * The parent's calls that replace a service account's root, through its
 * link: the account sets `next` as its root and uninstalls the current
 * grant root (`currentPermissionId`), so every grant under the old key
 * fails at once. `next` is another key's grant root (`getSliceWalletGrantRoot`),
 * or `retired`: a root nobody can sign for
 * (`sliceWalletRetiredServiceAccountKey`). Where the account has no code,
 * `creation` (its KernelFactory call) deploys it first, in the same batch.
 */
export const getSliceWalletServiceAccountReplacementCalls = ({
  account,
  creation,
  currentPermissionId,
  next
}: {
  account: Address
  /** The account's creation, while it has no code. */
  creation?: { factory: Address; factoryData: Hex }
  currentPermissionId: Hex
  next: { installs: readonly SliceKernelInstall[] } | "retired"
}): { data: Hex; to: Address; value: bigint }[] => {
  const { addresses } = resolveSliceWalletDeploymentProfile()
  const packages: readonly SliceKernelInstall[] =
    next === "retired"
      ? [
          {
            internalData: "0x",
            module: addresses.rootValidator,
            moduleData: encodeSliceWalletRootInstallData({
              owners: [
                {
                  signer: encodeSliceWalletSessionSigner(
                    sliceWalletRetiredServiceAccountKey
                  )
                }
              ],
              salt: zeroHash
            }),
            moduleType: kernelModuleType.validator
          }
        ]
      : next.installs
  const setRoot = encodeFunctionData({
    abi: kernelSetRootAbi,
    args: [packages, true, encodeGrantRootUninstall(currentPermissionId)],
    functionName: "setRoot"
  })
  return [
    ...(creation === undefined
      ? []
      : [{ data: creation.factoryData, to: creation.factory, value: 0n }]),
    {
      data: encodeFunctionData({
        abi: parentExecutorAbi,
        args: [
          account,
          kernelSingleExecutionMode,
          concat([account, numberToHex(0n, { size: 32 }), setRoot])
        ],
        functionName: "execute"
      }),
      to: addresses.parentExecutor,
      value: 0n
    }
  ]
}
