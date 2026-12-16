import { type Address, isAddressEqual } from "viem"
import { assertSliceWalletAccountIndex } from "./accountIndex"
import { sliceWalletAccountTargetOwnerLimit } from "./accountTarget"
import { kernelModuleType } from "./kernel/constants"
import {
  resolveSliceWalletDeployment,
  resolveSliceWalletDeploymentProfileId,
  SliceWalletDeploymentProfileError,
  sliceWalletDeploymentProfiles
} from "./kernel/deploymentProfiles"
import {
  getKernelProxyInitCodeHash,
  predictKernelAddress
} from "./kernel/factory"
import { isLocalOwnerCredential } from "./localOwner"
import { getSliceWalletCreationOwners } from "./ownerKey"
import { buildRecoveryPermissionInitConfig } from "./recovery"
import type {
  SliceWalletCreationOwners,
  SliceWalletRegisteredRootCredential
} from "./types/account"
import type { SliceKernelInstall } from "./types/kernel"
import type {
  PredictSliceWalletKernelAccountAddressParameters,
  SliceWalletRecoveryGuardians
} from "./types/recovery"
import {
  encodeSliceWalletRootInstallData,
  sliceWalletRootCreationSalt
} from "./weightedRoot"

/** An undeployed signer must belong to the immutable creation, even when a lookup returns a full set. */
export const readSliceWalletCreationOwners = ({
  credentialIdHash,
  publicKey,
  creationLocalSigner,
  creationOwners
}: SliceWalletRegisteredRootCredential & {
  creationOwners?: readonly SliceWalletRegisteredRootCredential[]
}) => {
  if (!creationOwners)
    return getSliceWalletCreationOwners({
      credentialIdHash,
      publicKey,
      creationLocalSigner
    })
  if (creationLocalSigner !== undefined)
    throw new Error("Ambiguous creation owners.")
  if (
    !creationOwners.some(
      (owner) =>
        owner.credentialIdHash.toLowerCase() ===
          credentialIdHash.toLowerCase() &&
        owner.publicKey.toLowerCase() === publicKey.toLowerCase()
    )
  )
    throw new Error("The signing key was not a creation owner.")
  return creationOwners
}

/** Install the creation owners at weight one each, in canonical signer order. */
export const encodeSliceWalletRootValidatorData = (
  input:
    | SliceWalletRegisteredRootCredential
    | readonly SliceWalletRegisteredRootCredential[]
) => {
  const owners =
    "publicKey" in input ? getSliceWalletCreationOwners(input) : input
  if (owners.length > sliceWalletAccountTargetOwnerLimit)
    throw new Error("Too many creation owners.")
  const credentials = new Set<string>()
  const keys = owners.map((owner) => {
    isLocalOwnerCredential(owner)
    const id = owner.credentialIdHash.toLowerCase()
    if (credentials.has(id)) throw new Error("Duplicate creation credential.")
    credentials.add(id)
    // Only keys enter the root. Never forward a row's other fields as a signer.
    return { publicKey: owner.publicKey }
  })
  return encodeSliceWalletRootInstallData({
    owners: keys,
    salt: sliceWalletRootCreationSalt
  })
}

export const sliceWalletKernelProxyInitCodeHash = getKernelProxyInitCodeHash(
  resolveSliceWalletDeployment({ chainId: 8453 }).implementation
)

const getRootInstall = (
  credential: Parameters<typeof encodeSliceWalletRootValidatorData>[0],
  rootValidator: `0x${string}`
): SliceKernelInstall => ({
  internalData: "0x",
  module: rootValidator,
  moduleData: encodeSliceWalletRootValidatorData(credential),
  moduleType: kernelModuleType.validator
})

export const predictSliceWalletKernelAccountAddressFromInitConfig = ({
  chainId,
  credential,
  owners,
  factoryVersion,
  index = 0n,
  initConfig = []
}: SliceWalletCreationOwners & {
  chainId: number
  factoryVersion?: string
  index?: bigint
  initConfig?: readonly SliceKernelInstall[]
}) => {
  assertSliceWalletAccountIndex(Number(index))
  const deployment = resolveSliceWalletDeployment({ chainId, factoryVersion })
  return predictKernelAddress({
    factory: deployment.factory,
    implementation: deployment.implementation,
    nonce: index,
    packages: [
      getRootInstall(owners ?? credential, deployment.rootValidator),
      ...initConfig
    ]
  })
}

export const deriveSliceWalletRecoveryBootstrap = async ({
  chainId,
  factoryVersion,
  index = 0n,
  recoveryGuardians,
  ...creation
}: PredictSliceWalletKernelAccountAddressParameters) => {
  assertSliceWalletAccountIndex(Number(index))
  const recovery = await buildRecoveryPermissionInitConfig({
    chainId,
    factoryVersion,
    recoveryGuardians
  })
  return {
    account: predictSliceWalletKernelAccountAddressFromInitConfig({
      chainId,
      ...creation,
      factoryVersion,
      index,
      initConfig: recovery.initConfig
    }),
    permissionId: recovery.permissionId
  }
}

export const predictSliceWalletKernelAccountAddress = async (
  parameters: SliceWalletCreationOwners &
    Omit<
      PredictSliceWalletKernelAccountAddressParameters,
      "recoveryGuardians" | keyof SliceWalletCreationOwners
    > & { recoveryGuardians: SliceWalletRecoveryGuardians | null }
) =>
  parameters.recoveryGuardians === null
    ? predictSliceWalletKernelAccountAddressFromInitConfig(parameters)
    : (
        await deriveSliceWalletRecoveryBootstrap({
          ...parameters,
          recoveryGuardians: parameters.recoveryGuardians
        })
      ).account

/** An extension owner belongs to the account that enrolled it. Sibling
 * registrations use only the passkey, even if they share its guardians. */
export const getSliceWalletRecoveryCredentialAt = (
  credential: SliceWalletRegisteredRootCredential,
  sourceIndex: number,
  index: bigint
): SliceWalletRegisteredRootCredential =>
  index === BigInt(sourceIndex)
    ? credential
    : {
        credentialIdHash: credential.credentialIdHash,
        publicKey: credential.publicKey
      }

// Recovery may be installed at creation or later, or replaced with another key.
// Explicit genesis installs preserve that original lineage; otherwise infer
// recovery-at-creation or root-only creation from the original owners.
// accountIndex belongs to the encoded source account; parameters.index is the
// requested destination/sibling index (default 0), not an alias of accountIndex.
const resolveUnderProfile = async ({
  account,
  accountIndex,
  initConfig: genesis,
  ...parameters
}: PredictSliceWalletKernelAccountAddressParameters & {
  account: Address
  accountIndex: number
  initConfig?: readonly SliceKernelInstall[]
}) => {
  const encoded = { ...parameters, index: BigInt(accountIndex) }
  let initConfig = genesis
  if (initConfig === undefined) {
    const recovery = await buildRecoveryPermissionInitConfig(parameters)
    const initial = predictSliceWalletKernelAccountAddressFromInitConfig({
      ...encoded,
      initConfig: recovery.initConfig
    })
    initConfig = isAddressEqual(initial, account) ? recovery.initConfig : []
  }
  if (
    !isAddressEqual(
      predictSliceWalletKernelAccountAddressFromInitConfig({
        ...encoded,
        initConfig
      }),
      account
    )
  )
    return null
  return {
    account: predictSliceWalletKernelAccountAddressFromInitConfig({
      chainId: parameters.chainId,
      factoryVersion: parameters.factoryVersion,
      index: parameters.index,
      ...(parameters.credential
        ? {
            credential: getSliceWalletRecoveryCredentialAt(
              parameters.credential,
              accountIndex,
              parameters.index ?? 0n
            )
          }
        : { owners: parameters.owners }),
      initConfig
    }),
    initConfig
  }
}

/**
 * The account a recovery's data names, under the profile that created it,
 * never assumed to be the current one: `factoryVersion` first, where given,
 * then each other released profile the chain runs. The first whose creation
 * derives `account` answers, with its `factoryVersion`. It throws where none
 * does, where the chain runs none of them, and for data no profile reads.
 */
export const resolveSliceWalletRecoveryAccount = async (
  parameters: Parameters<typeof resolveUnderProfile>[0]
) => {
  const candidates = [
    ...new Set([
      ...(parameters.factoryVersion === undefined
        ? []
        : [resolveSliceWalletDeploymentProfileId(parameters.factoryVersion)]),
      ...sliceWalletDeploymentProfiles.map(({ id }) => id)
    ])
  ]
  let notRun: SliceWalletDeploymentProfileError | undefined
  let run = false
  for (const factoryVersion of candidates) {
    let resolved: Awaited<ReturnType<typeof resolveUnderProfile>>
    try {
      resolved = await resolveUnderProfile({ ...parameters, factoryVersion })
    } catch (error) {
      // A profile the chain doesn't run creates nothing there.
      if (!(error instanceof SliceWalletDeploymentProfileError)) throw error
      notRun ??= error
      continue
    }
    run = true
    if (resolved !== null) return { ...resolved, factoryVersion }
  }
  if (!run && notRun !== undefined) throw notRun
  throw new Error("Recovery data does not match its passkey account.")
}
