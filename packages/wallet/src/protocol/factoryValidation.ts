import {
  type Address,
  decodeFunctionData,
  type Hex,
  isAddressEqual,
  keccak256
} from "viem"
import { kernelFactoryAbi } from "./kernel/abi"
import {
  getSliceWalletCreationProfiles,
  isSliceWalletProfileContract,
  resolveSliceWalletDeployment
} from "./kernel/deploymentProfiles"
import {
  getKernelStakerFactoryArgs,
  predictKernelAddress
} from "./kernel/factory"
import { assertRecoveryPermissionInitConfig } from "./recovery"
import { readSliceWalletRootInstalls } from "./rootInstalls"
import type { BuildSliceWalletPermissionEnableTypedDataParameters } from "./types/permission"
import {
  readSliceWalletRootInstallData,
  sliceWalletRootCreationSalt
} from "./weightedRoot"

/**
 * Reads a counterfactual account's deployment as proofs and ERC-6492
 * signatures carry it: the KernelFactory call itself, never the Staker that
 * UserOperations deploy through, so it verifies on any chain with Kernel.
 * Its root is its owners under the creation salt (`rootOwners`, each
 * passkey's owner id, `getSliceWalletOwnerId`, the only part of a key
 * the creation names), and `rootInstallHash` the install hash every
 * approval signs until a recovery installs another.
 *
 * The creation may be under any released profile the chain runs, read from
 * the factory and the root it names (`getSliceWalletCreationProfiles`),
 * never assumed to be the current one: the one recorded for the account
 * (`factoryVersion`) is tried first, and with `account` only a profile
 * whose creation derives that address is taken. The answer's
 * `factoryVersion` is the creation's profile.
 */
export const assertSliceWalletFactoryArgs = async ({
  account,
  client,
  chainId,
  factory,
  factoryData,
  factoryVersion
}: {
  /** The account the creation must derive. */
  account?: Address
  client: BuildSliceWalletPermissionEnableTypedDataParameters["client"]
  chainId?: number
  factory: Address
  factoryData: Hex
  factoryVersion?: string
}) => {
  const chain = chainId ?? client.chain?.id ?? 8453
  if (!isSliceWalletProfileContract("factory", factory)) {
    throw new Error("Wallet factory must be the pinned KernelUUPS factory.")
  }
  const deployment = decodeFunctionData({
    abi: kernelFactoryAbi,
    data: factoryData
  })
  const [packages, nonce] = deployment.args
  const root = readSliceWalletRootInstalls(packages)
  const rootInstall =
    root === null ? null : readSliceWalletRootInstallData(root.rootData)
  if (
    root === null ||
    rootInstall === null ||
    rootInstall.salt.toLowerCase() !== sliceWalletRootCreationSalt
  ) {
    throw new Error(
      "Wallet factory data is not a canonical Slice root account."
    )
  }
  const candidates = getSliceWalletCreationProfiles({
    chainId: chain,
    factory,
    ...(factoryVersion === undefined ? {} : { factoryVersion }),
    rootValidator: root.rootValidator
  })
  // A root no released profile the chain runs creates with that factory.
  if (candidates.length === 0) {
    throw new Error(
      "Wallet factory data is not a canonical Slice root account."
    )
  }
  const profile =
    account === undefined
      ? candidates[0]
      : candidates.find(({ addresses }) =>
          isAddressEqual(
            predictKernelAddress({
              factory,
              implementation: addresses.implementation,
              nonce,
              packages
            }),
            account
          )
        )
  if (profile === undefined) {
    throw new Error("Wallet factory data does not derive the claimed account.")
  }
  const initConfig = root.initConfig.map((install) => ({ ...install }))
  // Recovery is optional at creation (enrollment can skip it and the registry
  // records a null recovery), so a root-only account is canonical too. Any
  // other package must be exactly the canonical recovery permission of the
  // creation's profile.
  const recovery =
    initConfig.length === 0
      ? { permissionId: null, recoveryGuardians: null }
      : await assertRecoveryPermissionInitConfig({
          chainId: chain,
          client,
          factoryVersion: profile.id,
          initConfig
        })
  if (nonce > 31n) {
    throw new Error("Wallet factory nonce is not a supported account index.")
  }
  return {
    accountIndex: Number(nonce),
    factoryVersion: profile.id,
    initConfig,
    packages,
    recoveryGuardians: recovery.recoveryGuardians,
    recoveryPermissionId: recovery.permissionId,
    rootInstallHash: keccak256(root.rootData),
    rootOwners: rootInstall.owners
  }
}

/**
 * How a UserOperation deploys a counterfactual account: its KernelFactory
 * call through the chain's Slice Staker. Null where no Staker is provisioned.
 */
export const getSliceWalletUserOperationFactoryArgs = ({
  chainId,
  factory,
  factoryData,
  factoryVersion
}: {
  chainId: number
  factory: Address
  factoryData: Hex
  factoryVersion?: string
}) => {
  const { staker } = resolveSliceWalletDeployment({ chainId, factoryVersion })
  return staker === null
    ? null
    : getKernelStakerFactoryArgs({ factory, factoryData, staker })
}
