import { erc6492BootstrapFactoryAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  bytesToHex,
  decodeAbiParameters,
  decodeFunctionData,
  encodeFunctionData,
  type Hex,
  isAddressEqual,
  isHex,
  maxUint64,
  serializeErc6492Signature,
  slice,
  type TypedDataDefinition
} from "viem"
import {
  encodeSliceWalletGrantPermission,
  getSliceWalletGrantPermissionPackages,
  grantPolicyParameters,
  isAscendingGrantList,
  readSliceWalletGrantSignature,
  signSliceWalletGrant
} from "./grantSigning"
import {
  createsSliceWalletAccount,
  readSliceWalletErc6492Wrapper,
  readSliceWalletRootApprovalPasskeys
} from "./protocol/accountSignature"
import { getSliceWalletSignInPermissionNonceKey } from "./protocol/accountTargetMarkers"
import { sliceWalletKernelAddresses } from "./protocol/constants"
import {
  kernelApprovedInstallAbi,
  kernelFactoryAbi,
  kernelValidationManagementAbi
} from "./protocol/kernel/abi"
import { resolveSliceWalletDeployment } from "./protocol/kernel/deploymentProfiles"
import { encodeKernelPermissionUninstallCalls } from "./protocol/kernel/permission"
import { getKernelPermissionInstallState } from "./protocol/kernel/permissionState"
import { buildKernelInstallTypedData } from "./protocol/kernel/typedData"
import { encodeSliceWalletSessionSigner } from "./protocol/sessionKey"
import type { SliceKernelClient } from "./protocol/types/kernel"
import type { SliceWalletLeanSphincsOptions } from "./protocol/types/leanSphincs"
import type {
  SliceWalletGrantAudienceScopes,
  SliceWalletGrantLimits,
  SliceWalletSignInPermissionPreparation
} from "./types/grantPermission"

/*
 * An app's sign-in permission: a permission beside a Slice ID account's
 * root that signs ERC-8395 grants as the account with the app's leanSPHINCS
 * key, only within its audiences, scopes and limits and until it expires
 * (`grantSigning.ts`). GrantSignaturePolicy refuses every operation, so it
 * never executes or changes the account. It lives on the chain the
 * account's grants name, Ethereum for Slice ID.
 *
 * The root approves its exact packages at the permission's own install
 * nonce (`getSliceWalletSignInPermissionNonceKey`), so the approval stands
 * whatever else the account installs, and the account's `setNonce` on that
 * key voids it before the install. Until the permission is installed its
 * grants carry the approval in an ERC-6492 wrapper: Slice's bootstrap
 * factory creates the account where it has no code, then hands Kernel's
 * `installModule` the approval, which anyone may. Once it is installed they
 * are bare, and uninstalling it voids every grant it signed
 * (`buildSliceWalletSignInPermissionRevocationCalls`).
 */

/**
 * A sign-in permission for an app's audiences and scopes (each list's
 * distinct hashes, in ascending order), its grant limits and its expiry:
 * its packages, its id, its configuration hash and the install nonce the
 * root approves it at.
 */
export const getSliceWalletSignInPermission = ({
  audienceScopes,
  limits,
  signer,
  validUntil
}: {
  audienceScopes: SliceWalletGrantAudienceScopes
  limits: SliceWalletGrantLimits
  /** The leanSPHINCS key's ERC-7913 signer. */
  signer: Hex
  /** When the permission stops signing, in seconds. */
  validUntil: number
}) => {
  const permission = getSliceWalletGrantPermissionPackages({
    audienceScopes,
    limits,
    signer,
    validUntil
  })
  return {
    ...permission,
    installNonce: getSliceWalletSignInPermissionNonceKey(permission.id) << 64n
  }
}

/**
 * What the account's root signs to approve a sign-in permission: Kernel's
 * `InstallPackages` of its packages at its install nonce, on the chain its
 * grants name.
 */
export const buildSliceWalletSignInPermissionInstallTypedData = ({
  account,
  chainId,
  permission
}: {
  account: Address
  chainId: number
  permission: ReturnType<typeof getSliceWalletSignInPermission>
}) =>
  buildKernelInstallTypedData({
    account,
    chainId,
    nonce: permission.installNonce,
    packages: permission.installs
  })

/**
 * The account's calls that end a sign-in permission on the chain its grants
 * name, from one code read and one multicall: where it is installed, its
 * uninstall, which voids every grant it signed and retires its id;
 * otherwise its install nonce key's next sequence, which voids the root's
 * approval, so its grants' ERC-6492 install never runs. An account without
 * code there takes the call in the operation that deploys it.
 */
export const buildSliceWalletSignInPermissionRevocationCalls = async ({
  account,
  client,
  permission
}: {
  account: Address
  client: SliceKernelClient
  permission: ReturnType<typeof getSliceWalletSignInPermission>
}): Promise<{ data: Hex; to: Address; value: bigint }[]> => {
  const nonceKey = getSliceWalletSignInPermissionNonceKey(permission.id)
  const state = await getKernelPermissionInstallState({
    account,
    client,
    nonceKey,
    permission: permission.kernel
  })
  if (state.installed)
    return encodeKernelPermissionUninstallCalls(account, permission.kernel)
  return [
    {
      data: encodeFunctionData({
        abi: kernelValidationManagementAbi,
        args: [nonceKey, (state.installNonce & maxUint64) + 1n],
        functionName: "setNonce"
      }),
      to: account,
      value: 0n
    }
  ]
}

const encodeInstall = (
  permission: ReturnType<typeof getSliceWalletSignInPermission>,
  approval: Hex
) =>
  encodeFunctionData({
    abi: kernelApprovedInstallAbi,
    args: [false, permission.installNonce, permission.installs, approval],
    functionName: "installModule"
  })

/**
 * The ERC-6492 preparation a sign-in permission's grants carry until it is
 * installed: the bootstrap factory's `deployAndCall` of the account's
 * creation (KernelFactory answers an existing account and changes nothing),
 * then Kernel's `installModule` with the root's approval
 * (`buildSliceWalletSignInPermissionInstallTypedData`).
 */
export const getSliceWalletSignInPermissionPreparation = ({
  approval,
  chainId,
  creation,
  permission
}: {
  /** The root's approval, as Kernel's `installModule` takes it. */
  approval: Hex
  chainId: number
  /** The account's creation: KernelFactory's `deploy` call. */
  creation: { factoryData: Hex }
  permission: ReturnType<typeof getSliceWalletSignInPermission>
}): SliceWalletSignInPermissionPreparation => {
  const factory = resolveSliceWalletDeployment({
    chainId
  }).erc6492BootstrapFactory
  if (factory === undefined)
    throw new Error("Slice's ERC-6492 bootstrap factory isn't on this chain.")
  const deploy = decodeFunctionData({
    abi: kernelFactoryAbi,
    data: creation.factoryData
  })
  if (deploy.functionName !== "deploy")
    throw new Error("An account's creation is KernelFactory's deploy.")
  const [packages, index] = deploy.args
  return {
    address: factory,
    data: encodeFunctionData({
      abi: erc6492BootstrapFactoryAbi,
      args: [packages, index, encodeInstall(permission, approval)],
      functionName: "deployAndCall"
    })
  }
}

/**
 * A sign-in permission's key, signing ERC-8395 grants as `account`: the
 * permission's signature, in the preparation's ERC-6492 wrapper until
 * `installed` says the permission is installed on the grants' chain. Its
 * signer, and so the permission, is under the verifier the key was made
 * under. The chain refuses a grant outside the permission's lists and
 * limits, or one that outlives it.
 */
export const createSliceWalletSignInPermissionSigner = ({
  account,
  audienceScopes,
  chainId,
  leanSphincs,
  limits,
  preparation,
  privateKey,
  validUntil,
  verifier
}: {
  account: Address
  audienceScopes: SliceWalletGrantAudienceScopes
  /** The chain the account's grants are signed on, Ethereum's for Slice ID. */
  chainId: number
  leanSphincs?: SliceWalletLeanSphincsOptions
  limits: SliceWalletGrantLimits
  preparation: SliceWalletSignInPermissionPreparation
  /** The leanSPHINCS private key: its seed, then its key. */
  privateKey: Uint8Array
  validUntil: number
  /** The leanSPHINCS verifier the key was made under. */
  verifier: Address
}) => {
  const signer = encodeSliceWalletSessionSigner(
    bytesToHex(privateKey.subarray(32)),
    verifier
  )
  const permission = getSliceWalletSignInPermission({
    audienceScopes,
    limits,
    signer,
    validUntil
  })
  return {
    permission,
    signer,
    signTypedData: async (
      typedData: TypedDataDefinition,
      { installed = false }: { installed?: boolean } = {}
    ): Promise<Hex> => {
      const signature = await signSliceWalletGrant({
        account,
        chainId,
        ...(leanSphincs === undefined ? {} : { leanSphincs }),
        permission,
        privateKey,
        signer,
        typedData,
        validation: "permission"
      })
      return installed
        ? signature
        : serializeErc6492Signature({ ...preparation, signature })
    }
  }
}

/**
 * The install a preparation carries, exactly as Slice writes it, or null:
 * the bootstrap factory's `deployAndCall` of a creation of `account`, then
 * Kernel's `installModule` of a sign-in permission with `signer`'s key at
 * its own install nonce. Its creation, the permission's id and the root's
 * approval.
 */
const readInstall = (
  account: Address,
  target: Address,
  preparation: Hex,
  signer: Hex
) => {
  if (
    !isAddressEqual(target, sliceWalletKernelAddresses.erc6492BootstrapFactory)
  )
    return null
  const outer = decodeFunctionData({
    abi: erc6492BootstrapFactoryAbi,
    data: preparation
  })
  if (outer.functionName !== "deployAndCall") return null
  const [packages, index, call] = outer.args
  if (
    encodeFunctionData({
      abi: erc6492BootstrapFactoryAbi,
      args: [packages, index, call],
      functionName: "deployAndCall"
    }) !== preparation
  )
    return null
  const creation = { index, packages }
  if (!createsSliceWalletAccount(account, creation)) return null
  // The call's whole encoding is compared below, its nonce and flag
  // included.
  const [, , installs, approval] = decodeFunctionData({
    abi: kernelApprovedInstallAbi,
    data: call
  }).args
  const [policy] = installs
  if (policy === undefined) return null
  const [validUntil, limits] = decodeAbiParameters(
    grantPolicyParameters,
    slice(policy.moduleData, 32)
  )
  if (
    limits.anyAudience ||
    limits.anyScope ||
    !isAscendingGrantList(limits.audiences) ||
    !isAscendingGrantList(limits.scopes)
  )
    return null
  const expected = encodeSliceWalletGrantPermission({
    audiences: limits.audiences,
    limits: {
      maxRemainingDelegations: limits.maxRemainingDelegations,
      maxRequestValiditySeconds: limits.maxRequestValiditySeconds,
      maxSessionSeconds: Number(limits.maxSessionSeconds)
    },
    scopes: limits.scopes,
    signer,
    validUntil
  })
  const permission = {
    ...expected,
    installNonce: getSliceWalletSignInPermissionNonceKey(expected.id) << 64n
  }
  return encodeInstall(permission, approval) === call
    ? { approval, creation, permissionId: expected.id }
    : null
}

/**
 * A sign-in permission's signature of a grant, read from the signature
 * alone: bare (the permission installed), or in the ERC-6492 wrapper whose
 * preparation is exactly its install
 * (`getSliceWalletSignInPermissionPreparation`, under the key the signature
 * names). The permission's id, its key's signer and, for a wrapped one, the
 * creation and the root's approval with the passkeys it names. Null for
 * anything else.
 *
 * Every part is taken in its one encoding only. The answer says what the
 * bytes are, not that the signature is valid: the chain checks it.
 */
export const parseSliceWalletSignInPermissionSignature = ({
  account,
  signature
}: {
  account: Address
  signature?: unknown
}) => {
  if (
    typeof signature !== "string" ||
    !isHex(signature, { strict: true }) ||
    signature.length % 2 !== 0
  )
    return null
  try {
    const given = signature.toLowerCase() as Hex
    const wrapper = readSliceWalletErc6492Wrapper(given)
    const bare = wrapper?.signature ?? given
    const grant = readSliceWalletGrantSignature(bare)
    if (grant === null || grant.permissionId === null) return null
    if (wrapper === null)
      return {
        install: null,
        permissionId: grant.permissionId,
        signature: bare,
        signer: grant.signer
      }
    const install = readInstall(
      account,
      wrapper.target,
      wrapper.preparation,
      grant.signer
    )
    if (install === null || install.permissionId !== grant.permissionId)
      return null
    return {
      install: {
        approval: install.approval,
        creation: install.creation,
        passkeys: readSliceWalletRootApprovalPasskeys(install.approval)
      },
      permissionId: grant.permissionId,
      signature: bare,
      signer: grant.signer
    }
  } catch {
    // Bytes that decode as none of the above are no sign-in permission's.
    return null
  }
}
