import { type Address, isAddress, isAddressEqual } from "viem"
import { entryPoint09Abi } from "viem/account-abstraction"
import {
  getSliceWalletChainPolicy,
  sliceWalletDevelopmentChainIds
} from "../chains"
import type {
  SliceWalletDeploymentProfile,
  SliceWalletDeploymentProfileId,
  SliceWalletEntryPoint
} from "../types/deploymentProfile"

export const sliceWalletKernelV4Ep09R1DeploymentProfileId =
  "slice-kernel-v4-ep09-r1" as const satisfies SliceWalletDeploymentProfileId

export const sliceWalletCurrentDeploymentProfileId =
  sliceWalletKernelV4Ep09R1DeploymentProfileId

const kernelV4Ep09R1ContractKeys = Object.freeze({
  erc6492BootstrapFactory: "erc6492BootstrapFactory",
  entryPoint: "entryPoint",
  factory: "kernelFactory",
  implementation: "kernelImplementation",
  rootValidator: "weightedValidator",
  staker: "sliceStaker"
} as const)

const kernelV4Ep09R1Profile = Object.freeze({
  // Written out, never read from the manifest: an account created under this
  // profile keeps them however later deployments change it.
  addresses: Object.freeze({
    compositeKeyVerifier: "0xDFe90F3f030a9DD289DfdbE4a7431B7b56313E3E",
    factory: "0x0b114d517D58D47085D74F78B7F47c862a06D53b",
    grantSignaturePolicy: "0x2fa575Cf8467A1077b0189a04a517906777410E9",
    implementation: "0xC73f4209424B0c9D0b0BA9e6B8cd82c48818af07",
    leanSphincsVerifier: "0x911A26244ad217f5992b6540c8171560f86c878b",
    p256KeyVerifier: "0x9081FB14d46a9502Dc06705524dA1881080eD6fb",
    parentExecutor: "0x8EcdfA0A6381469372E7fCA40257fc337C4FfAD6",
    rootValidator: "0x83c81ad23A7dA2B73Cb81bd14A2D4CeEE3631866",
    scopedCallPolicy: "0xddDcbF4e7F844a60fB29441d073dc7fD39DF8b58",
    timelockPolicy: "0xe0a3Da23878746eD230A9189674690baA75aBfd7",
    weightedSigner: "0xD026c00C33c06a32b770d68e490cb295583e05Fb"
  }),
  contractKeys: kernelV4Ep09R1ContractKeys,
  entryPointVersion: "0.9",
  id: sliceWalletKernelV4Ep09R1DeploymentProfileId,
  kernelVersion: "0.4.0",
  proxyRuntimeCodeHash:
    "0xaaa52c8cc8a0e3fd27ce756cc6b4e70c51423e9b597b11f32d3e49f8b1fc890d"
} as const satisfies SliceWalletDeploymentProfile)

export const sliceWalletKernelV4Ep09RehearsalDeploymentProfileId =
  "slice-kernel-v4-ep09-rehearsal" as const satisfies SliceWalletDeploymentProfileId

/**
 * r1 with the leanSPHINCS verifier that stands in for the Foundation's
 * (`leanSphincsRehearsalVerifier`, the testnet verifier deployed again from
 * its bytecode): what adopting the Foundation's verifier changes, and
 * nothing else. Only development chains, where it is deployed, resolve it.
 */
const kernelV4Ep09RehearsalProfile = Object.freeze({
  ...kernelV4Ep09R1Profile,
  addresses: Object.freeze({
    ...kernelV4Ep09R1Profile.addresses,
    leanSphincsVerifier: "0x02aFF1dC682Bc36f6d2BC6A8Af2D69Fe30d03cF3"
  }),
  developmentOnly: true,
  id: sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
} as const satisfies SliceWalletDeploymentProfile)

export const sliceWalletDeploymentProfiles = Object.freeze([
  kernelV4Ep09R1Profile,
  kernelV4Ep09RehearsalProfile
] as const satisfies readonly SliceWalletDeploymentProfile[])

export class SliceWalletDeploymentProfileError extends Error {}

/**
 * Whether `address` is `contract` in some released profile: a verifier a key
 * made under any of them may name, or a module an account of any of them
 * may hold.
 */
export const isSliceWalletProfileContract = (
  contract: keyof SliceWalletDeploymentProfile["addresses"],
  address: Address
) =>
  isAddress(address, { strict: false }) &&
  sliceWalletDeploymentProfiles.some((profile) =>
    isAddressEqual(profile.addresses[contract], address)
  )

export const resolveSliceWalletDeploymentProfile = (
  selector?: string,
  defaultSelector: string = sliceWalletCurrentDeploymentProfileId
): SliceWalletDeploymentProfile => {
  const selectedProfile = selector ?? defaultSelector
  const profile = sliceWalletDeploymentProfiles.find(
    (candidate) => candidate.id === selectedProfile
  )
  if (profile === undefined) {
    throw new SliceWalletDeploymentProfileError(
      `Unknown Slice Wallet deployment profile: ${selectedProfile}.`
    )
  }
  return profile
}

export const resolveSliceWalletDeploymentProfileId = (selector?: string) =>
  resolveSliceWalletDeploymentProfile(selector).id

const isDevelopmentChain = (chainId: number) =>
  sliceWalletDevelopmentChainIds.includes(
    chainId as (typeof sliceWalletDevelopmentChainIds)[number]
  )

/** Whether `chainId` runs `profile`: its EntryPoint and Kernel are the chain's. */
const isProvisioned = (
  profile: SliceWalletDeploymentProfile,
  chainId: number
) => {
  const { contracts } = getSliceWalletChainPolicy(chainId)
  return (
    contracts[profile.contractKeys.entryPoint].version ===
      profile.entryPointVersion &&
    contracts[profile.contractKeys.implementation].version ===
      profile.kernelVersion &&
    (profile.developmentOnly !== true || isDevelopmentChain(chainId))
  )
}

/**
 * Every root validator a released profile installs, each once, oldest
 * first: the roots an account may hold, whichever profile created it.
 */
export const sliceWalletRootValidators: readonly Address[] = Object.freeze([
  ...new Map(
    sliceWalletDeploymentProfiles.map(({ addresses: { rootValidator } }) => [
      rootValidator.toLowerCase(),
      rootValidator
    ])
  ).values()
])

/**
 * The released profiles `chainId` runs that `matches`, the one recorded for
 * the account (`factoryVersion`) first, then oldest first.
 */
const profilesFor = (
  chainId: number,
  factoryVersion: string | undefined,
  matches: (profile: SliceWalletDeploymentProfile) => boolean
) =>
  sliceWalletDeploymentProfiles
    .filter((profile) => isProvisioned(profile, chainId) && matches(profile))
    .sort(
      (left, right) =>
        Number(right.id === factoryVersion) - Number(left.id === factoryVersion)
    )

/**
 * Every released profile `chainId` runs, oldest first: those an account
 * there may have been created under.
 */
export const getSliceWalletChainProfiles = (chainId: number) =>
  profilesFor(chainId, undefined, () => true)

/**
 * The profiles an account's creation may be under: those `chainId` runs
 * whose factory and root validator the creation names. Several may create
 * alike (they differ only in what later keys and accounts name): the one
 * recorded for the account (`factoryVersion`) first, then oldest first.
 * Which of them derives the account's address is the caller's to check.
 */
export const getSliceWalletCreationProfiles = ({
  chainId,
  factory,
  factoryVersion,
  rootValidator
}: {
  chainId: number
  factory: Address
  factoryVersion?: string
  rootValidator: Address
}) =>
  profilesFor(
    chainId,
    factoryVersion,
    ({ addresses }) =>
      isAddressEqual(addresses.factory, factory) &&
      isAddressEqual(addresses.rootValidator, rootValidator)
  )

/**
 * The profile of the root an account holds on `chainId`, by the root
 * validator the chain names (Kernel's `root()`), or its creation's where it
 * has no code: the account's own profile (`factoryVersion`) while it is
 * that root's, else the oldest released one `chainId` runs. Profiles that
 * share a root share its recovery modules, so either answers the root's
 * owners and recovery alike. Null for a root no released profile installs.
 */
export const resolveSliceWalletRootProfile = ({
  chainId,
  factoryVersion,
  rootValidator
}: {
  chainId: number
  factoryVersion?: string
  rootValidator: Address
}): SliceWalletDeploymentProfile | null =>
  profilesFor(chainId, factoryVersion, ({ addresses }) =>
    isAddressEqual(addresses.rootValidator, rootValidator)
  )[0] ?? null

/** What an account holds of its profile: its root validator and modules. */
const accountContracts = [
  "grantSignaturePolicy",
  "parentExecutor",
  "rootValidator",
  "scopedCallPolicy",
  "timelockPolicy",
  "weightedSigner"
] as const

/** The verifiers the keys a profile makes name. */
const keyVerifiers = [
  "compositeKeyVerifier",
  "leanSphincsVerifier",
  "p256KeyVerifier"
] as const

/**
 * Whether `chainId` runs `profile`'s verifiers: a development chain runs
 * them all, another once its manifest records each one's runtime.
 */
const runsVerifiers = (
  profile: SliceWalletDeploymentProfile,
  chainId: number
) => {
  if (isDevelopmentChain(chainId)) return true
  const contracts = Object.values(getSliceWalletChainPolicy(chainId).contracts)
  return keyVerifiers.every((verifier) =>
    contracts.some(
      ({ address, runtimeCodeHash }) =>
        address !== null &&
        runtimeCodeHash !== null &&
        isAddressEqual(address, profile.addresses[verifier])
    )
  )
}

/**
 * The released profiles `chainId` runs whose keys an account of
 * `factoryVersion` (its own profile) takes, oldest first: those installing
 * its root validator and modules, its own among them. They differ at most
 * in the verifiers their keys name.
 */
export const getSliceWalletKeyProfiles = ({
  chainId,
  factoryVersion
}: {
  chainId: number
  factoryVersion: string
}) => {
  const account = resolveSliceWalletDeploymentProfile(factoryVersion)
  return profilesFor(chainId, undefined, ({ addresses }) =>
    accountContracts.every((contract) =>
      isAddressEqual(addresses[contract], account.addresses[contract])
    )
  )
}

/**
 * The profile an account's new keys are made under on `chainId`: an added
 * passkey, a recovered owner, a key move's target, a guardian or a session
 * key. The newest of `getSliceWalletKeyProfiles` whose verifiers the chain
 * runs, for the account's own profile (`factoryVersion`: its creation's, or
 * its root's, `resolveSliceWalletRootProfile`); the account's own where
 * none does. A key made before keeps the verifier it names.
 */
export const resolveSliceWalletKeyProfile = ({
  chainId,
  factoryVersion
}: {
  chainId: number
  factoryVersion: string
}): SliceWalletDeploymentProfile =>
  getSliceWalletKeyProfiles({ chainId, factoryVersion })
    .filter((profile) => runsVerifiers(profile, chainId))
    .at(-1) ?? resolveSliceWalletDeploymentProfile(factoryVersion)

export const resolveSliceWalletDeployment = ({
  chainId,
  factoryVersion
}: {
  chainId: number
  factoryVersion?: string
}) => {
  const profile = resolveSliceWalletDeploymentProfile(factoryVersion)
  const manifest = getSliceWalletChainPolicy(chainId)
  const entryPoint = manifest.contracts[profile.contractKeys.entryPoint]
  const erc6492BootstrapFactory =
    manifest.contracts[profile.contractKeys.erc6492BootstrapFactory]
  const staker = manifest.contracts[profile.contractKeys.staker]
  const development = isDevelopmentChain(chainId)
  if (!isProvisioned(profile, chainId)) {
    throw new SliceWalletDeploymentProfileError(
      `Slice Wallet deployment profile ${profile.id} is not provisioned on chain ${chainId}.`
    )
  }
  // A recorded address is not a deployment: outside development chains, a
  // contract counts only once the chain's runtime code was observed.
  const deployed = (contract: { runtimeCodeHash: string | null }) =>
    contract.runtimeCodeHash !== null || development
  const entryPointContract: SliceWalletEntryPoint = {
    abi: entryPoint09Abi,
    address: entryPoint.address,
    version: entryPoint.version
  }
  return {
    entryPoint: entryPointContract,
    erc6492BootstrapFactory: deployed(erc6492BootstrapFactory)
      ? erc6492BootstrapFactory.address
      : undefined,
    // The profile's own: an account's address and root never follow the
    // manifest once its profile is released.
    factory: profile.addresses.factory,
    implementation: profile.addresses.implementation,
    manifest,
    profile,
    rootValidator: profile.addresses.rootValidator,
    /**
     * Slice's Staker, the factory deployment UserOperations name; null where
     * none is deployed, and accounts there cannot deploy through bundlers.
     */
    staker: deployed(staker) ? staker.address : null
  } as const
}
