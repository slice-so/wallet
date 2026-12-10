import { parentExecutorAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  bytesToHex,
  concat,
  decodeAbiParameters,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex,
  isAddressEqual,
  keccak256,
  maxUint48,
  numberToHex,
  pad,
  size,
  slice,
  stringToHex,
  type TypedDataDefinition,
  zeroHash
} from "viem"
import {
  encodeSliceWalletGrantPermission,
  getSliceWalletGrantPermissionPackages,
  grantPolicyParameters,
  isAscendingGrantList,
  readSliceWalletGrantSignature,
  signSliceWalletGrant
} from "./grantSigning"
import { serializeKernelErc6492Signature } from "./kernel/erc6492Bootstrap"
import { readSliceWalletAccountSignature } from "./protocol/accountSignature"
import { kernelSetRootAbi } from "./protocol/kernel/abi"
import {
  kernelModuleType,
  kernelSingleExecutionMode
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
  getSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsKeyBytes,
  sliceWalletLeanSphincsVerifiers
} from "./protocol/leanSphincs"
import { getSliceWalletSignerId } from "./protocol/ownerKey"
import { encodeSliceWalletSessionSigner } from "./protocol/sessionKey"
import type { SliceKernelInstall } from "./protocol/types/kernel"
import type { SliceWalletLeanSphincsOptions } from "./protocol/types/leanSphincs"
import { encodeSliceWalletRootInstallData } from "./protocol/weightedRoot"
import type {
  SliceWalletGrantAudienceScopes,
  SliceWalletGrantLimits
} from "./types/grantPermission"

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

/**
 * The leanSPHINCS key a retired service account's root names: a constant
 * nobody holds a secret for, so nothing signs as the account again. A hash,
 * padded to a key's bytes.
 */
export const sliceWalletRetiredServiceAccountKey = pad(
  keccak256(stringToHex("Slice service account root: no secret")),
  { dir: "right", size: sliceWalletLeanSphincsKeyBytes }
)

/** The retired key's owner id under each leanSPHINCS verifier it fits. */
const retiredOwnerIds = new Set(
  sliceWalletLeanSphincsVerifiers
    .filter(
      (verifier) =>
        getSliceWalletLeanSphincsProfile(verifier)?.keyBytes ===
        size(sliceWalletRetiredServiceAccountKey)
    )
    .map((verifier) =>
      getSliceWalletSignerId(
        encodeSliceWalletSessionSigner(
          sliceWalletRetiredServiceAccountKey,
          verifier
        )
      ).toLowerCase()
    )
)

/**
 * Whether a root's owners (their ids, `getSliceWalletSignerId`) are a
 * retired service account's: the retired key alone
 * (`sliceWalletRetiredServiceAccountKey`), under a leanSPHINCS verifier
 * Slice knows, so nobody signs for the root.
 */
export const isSliceWalletRetiredServiceAccountRoot = (
  owners: readonly Address[]
) => {
  const [owner, ...rest] = owners
  return (
    owner !== undefined &&
    rest.length === 0 &&
    retiredOwnerIds.has(owner.toLowerCase())
  )
}

const parentLinkParameters = [
  { name: "parent", type: "address" },
  { name: "generation", type: "uint256" }
] as const

const permissionRootUninstallParameters = [
  { name: "uninstallData", type: "bytes[]" }
] as const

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
  audienceScopes: SliceWalletGrantAudienceScopes
  limits: SliceWalletGrantLimits
  /** The leanSPHINCS key's ERC-7913 signer. */
  signer: Hex
}) =>
  getSliceWalletGrantPermissionPackages({
    audienceScopes,
    limits,
    signer,
    validUntil: Number(maxUint48)
  })

/** A creation's packages: the grant root, then the parent's link. */
const getCreationPackages = (
  root: ReturnType<typeof encodeSliceWalletGrantPermission>,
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
  root: ReturnType<typeof encodeSliceWalletGrantPermission>,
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
 * The account a service account key signs as, and its signature of an
 * ERC-8395 grant as the account's root: GrantSignaturePolicy's slot of the
 * grant and the key's WeightedSigner approval of Kernel's `TypedDataSign`
 * hash. The key's signer is under the verifier it was made under, which
 * the key records, and so is the account's address. The account is its
 * creation's, under `parent`, or `account` once its parent replaced its
 * key, which deployed it. A creation's grants are wrapped in ERC-6492 with
 * it until `deployed` says the account has code.
 */
export const createSliceWalletServiceAccount = ({
  audienceScopes,
  chainId,
  leanSphincs,
  limits,
  privateKey,
  verifier,
  ...location
}: {
  audienceScopes: SliceWalletGrantAudienceScopes
  /** The chain the account's grants are signed on, Ethereum's for Slice ID. */
  chainId: number
  leanSphincs?: SliceWalletLeanSphincsOptions
  limits: SliceWalletGrantLimits
  /** The leanSPHINCS private key: its seed, then its key. */
  privateKey: Uint8Array
  /** The leanSPHINCS verifier the key was made under. */
  verifier: Address
} & ({ parent: Address } | { account: Address })) => {
  const signer = encodeSliceWalletSessionSigner(
    bytesToHex(privateKey.subarray(32)),
    verifier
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
      const signature = await signSliceWalletGrant({
        account,
        chainId,
        ...(leanSphincs === undefined ? {} : { leanSphincs }),
        permission: root,
        privateKey,
        signer,
        typedData,
        validation: "root"
      })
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

/** A creation's grant root and link, exactly as Slice writes them, or null. */
const readCreation = (
  packages: readonly SliceKernelInstall[],
  signer: Hex,
  limits: SliceWalletGrantLimits
) => {
  const [policy, , link] = packages
  if (packages.length !== 3 || policy === undefined || link === undefined)
    return null
  const [validUntil, decoded] = decodeAbiParameters(
    grantPolicyParameters,
    slice(policy.moduleData, 32)
  )
  const [parent] = decodeAbiParameters(parentLinkParameters, link.moduleData)
  if (
    BigInt(validUntil) !== maxUint48 ||
    decoded.anyAudience ||
    decoded.anyScope ||
    !isAscendingGrantList(decoded.audiences) ||
    !isAscendingGrantList(decoded.scopes)
  )
    return null
  const root = encodeSliceWalletGrantPermission({
    audiences: decoded.audiences,
    limits,
    scopes: decoded.scopes,
    signer,
    validUntil: Number(maxUint48)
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
  limits: SliceWalletGrantLimits
  signature?: unknown
}) => {
  const read = readSliceWalletAccountSignature({ account, signature })
  if (read === null) return null
  try {
    const root = readSliceWalletGrantSignature(read.signature)
    if (root === null || root.permissionId !== null) return null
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
