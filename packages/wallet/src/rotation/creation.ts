import {
  type Address,
  decodeFunctionData,
  encodeFunctionData,
  getAddress,
  isAddressEqual
} from "viem"
import {
  encodeSliceWalletRootValidatorData,
  readSliceWalletCreationOwners
} from "../protocol/accountPrediction"
import { sliceWalletAccountTargetOwnerLimit } from "../protocol/accountTarget"
import {
  getKernelFactoryArgs,
  kernelFactoryAbi,
  kernelModuleType,
  predictKernelAddress,
  resolveSliceWalletDeployment,
  sliceWalletDeploymentProfiles
} from "../protocol/kernel"
import {
  buildRecoveryPermissionInitConfig,
  isSameSliceWalletRecoveryGuardians
} from "../protocol/recovery"
import type { SliceWalletCreationOwners } from "../protocol/types/account"
import type { SliceKernelInstall } from "../protocol/types/kernel"
import type { SliceWalletRegistryCredential } from "../types/registry"
import type { SliceWalletRelayCreation } from "../types/relay"
import type { SliceWalletAccountCreation } from "../types/rotation"

/**
 * The KernelFactory call that creates the account with its initial owners
 * and the recovery it was created with. It derives the account's address
 * on every chain, so it is checked against it.
 */
export const getSliceWalletAccountCreation = ({
  account,
  chainId,
  credential,
  owners,
  factoryVersion,
  index,
  initConfig = []
}: SliceWalletCreationOwners & {
  account?: Address
  chainId: number
  factoryVersion?: string
  index: bigint
  initConfig?: readonly SliceKernelInstall[]
}): SliceWalletAccountCreation => {
  const deployment = resolveSliceWalletDeployment({ chainId, factoryVersion })
  const packages: readonly SliceKernelInstall[] = [
    {
      internalData: "0x",
      module: deployment.rootValidator,
      moduleData: encodeSliceWalletRootValidatorData(owners ?? credential),
      moduleType: kernelModuleType.validator
    },
    ...initConfig
  ]
  const derived = predictKernelAddress({
    factory: deployment.factory,
    implementation: deployment.implementation,
    nonce: index,
    packages
  })
  if (account !== undefined && !isAddressEqual(derived, account)) {
    throw new Error("The account's creation does not derive its address.")
  }
  return {
    account: getAddress(derived),
    ...getKernelFactoryArgs({
      factory: deployment.factory,
      nonce: index,
      packages
    })
  }
}

/** Raised for a creation that isn't the canonical deployment of its account. */
export class SliceWalletAccountCreationError extends Error {
  constructor(message: string) {
    super(message)
    this.name = "SliceWalletAccountCreationError"
  }
}

/**
 * Refuses a creation unless it is exactly KernelFactory's `deploy` on this
 * chain, for a Slice account whose root is Slice's root validator
 * (WeightedValidator), and derives the account it names under one of the
 * released profiles provisioned there, whichever made it. A creation read
 * from storage, a link or a registry answer is not trusted: whoever sends
 * this call signs it with their own key.
 */
export const assertSliceWalletAccountCreation = ({
  account,
  chainId,
  creation
}: {
  /** The account the creation must derive. */
  account: Address
  chainId: number
  creation: SliceWalletAccountCreation
}) => {
  if (!isAddressEqual(creation.account, account)) {
    throw new SliceWalletAccountCreationError(
      "The creation names another account."
    )
  }
  const deployments = sliceWalletDeploymentProfiles.flatMap((profile) => {
    try {
      return [
        resolveSliceWalletDeployment({ chainId, factoryVersion: profile.id })
      ]
    } catch {
      return []
    }
  })
  const candidates = deployments.filter((candidate) =>
    isAddressEqual(candidate.factory, creation.factory)
  )
  if (candidates.length === 0) {
    throw new SliceWalletAccountCreationError(
      `The creation does not call Slice's KernelFactory on chain ${chainId}.`
    )
  }
  let packages: Parameters<typeof predictKernelAddress>[0]["packages"]
  let index: bigint
  try {
    const decoded = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: creation.factoryData
    })
    if (decoded.functionName !== "deploy") throw new Error("Not deploy.")
    ;[packages, index] = decoded.args
    // The exact encoding: nothing appended to the call.
    if (
      encodeFunctionData({
        abi: kernelFactoryAbi,
        args: decoded.args,
        functionName: "deploy"
      }).toLowerCase() !== creation.factoryData.toLowerCase()
    )
      throw new Error("Not canonical.")
  } catch {
    throw new SliceWalletAccountCreationError(
      "The creation is not KernelFactory's deploy call."
    )
  }
  const root = packages[0]
  if (
    root === undefined ||
    root.moduleType !== kernelModuleType.validator ||
    root.internalData !== "0x" ||
    !candidates.some(({ rootValidator }) =>
      isAddressEqual(root.module, rootValidator)
    )
  ) {
    throw new SliceWalletAccountCreationError(
      "The creation's root is not Slice's root validator."
    )
  }
  const derives = candidates.some(
    (deployment) =>
      isAddressEqual(root.module, deployment.rootValidator) &&
      isAddressEqual(
        predictKernelAddress({
          factory: deployment.factory,
          implementation: deployment.implementation,
          nonce: index,
          packages
        }),
        account
      )
  )
  if (!derives) {
    throw new SliceWalletAccountCreationError(
      "The creation does not derive the account."
    )
  }
}

/**
 * Rebuild the deployment and its starting settings from the registry.
 * Initial rows describe one creation together. Legacy lookups without a
 * registration kind also include later owners, so try their rows alone
 * if the whole set does not derive the account. Never search subsets.
 */
export const getSliceWalletRelayCreation = async ({
  account,
  chainId,
  credentials
}: {
  account: Address
  chainId: number
  credentials: readonly (Pick<
    SliceWalletRegistryCredential,
    | "accountIndex"
    | "credentialIdHash"
    | "creationOwners"
    | "factoryVersion"
    | "publicKey"
    | "creationLocalSigner"
    | "recoveryGuardians"
  > &
    Partial<Pick<SliceWalletRegistryCredential, "registrationKind">>)[]
}): Promise<SliceWalletRelayCreation | null> => {
  const initial = credentials.filter(
    ({ registrationKind }) =>
      registrationKind === "initial" || registrationKind === "sub_account"
  )
  const candidates = [initial]
  if (initial.length === 0) {
    const legacy = credentials.filter(
      ({ registrationKind }) => registrationKind === undefined
    )
    if (legacy.length > 1) candidates.push(legacy)
    for (const row of legacy) candidates.push([row])
  }
  for (const rows of candidates) {
    const first = rows[0]
    if (!first || rows.length > sliceWalletAccountTargetOwnerLimit) continue
    const { accountIndex, factoryVersion, recoveryGuardians } = first
    try {
      if (
        rows.some(
          (row) =>
            row.accountIndex !== accountIndex ||
            row.factoryVersion !== factoryVersion ||
            (recoveryGuardians === null || row.recoveryGuardians === null
              ? recoveryGuardians !== row.recoveryGuardians
              : !isSameSliceWalletRecoveryGuardians(
                  recoveryGuardians,
                  row.recoveryGuardians
                ))
        )
      )
        continue
      // A bounded relay inventory can include only part of the creation.
      // Every returned creation row must belong to the same original set.
      const owners =
        rows.length === 1
          ? readSliceWalletCreationOwners(first)
          : (first.creationOwners ??
            rows.map(({ credentialIdHash, publicKey }) => ({
              credentialIdHash,
              publicKey
            })))
      if (first.creationOwners) {
        for (const row of rows)
          readSliceWalletCreationOwners({ ...row, creationOwners: owners })
      }
      const recovery =
        recoveryGuardians === null
          ? null
          : await buildRecoveryPermissionInitConfig({
              chainId,
              factoryVersion,
              recoveryGuardians
            })
      const call = getSliceWalletAccountCreation({
        account,
        chainId,
        owners,
        factoryVersion,
        index: BigInt(accountIndex),
        ...(recovery === null ? {} : { initConfig: recovery.initConfig })
      })
      assertSliceWalletAccountCreation({ account, chainId, creation: call })
      return {
        call,
        owners,
        recovery:
          recovery === null || recoveryGuardians === null
            ? null
            : { permissionId: recovery.permissionId, recoveryGuardians }
      }
    } catch {
      // No creation under these owners and settings derives this account.
    }
  }
  return null
}

/** The verified KernelFactory call, without the relay's starting settings. */
export const getSliceWalletRegistryAccountCreation = async (
  parameters: Parameters<typeof getSliceWalletRelayCreation>[0]
): Promise<SliceWalletAccountCreation | null> =>
  (await getSliceWalletRelayCreation(parameters))?.call ?? null
