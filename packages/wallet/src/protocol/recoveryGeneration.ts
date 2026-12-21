import {
  scopedCallPolicyAbi,
  timelockPolicyAbi,
  weightedSignerAbi
} from "@slicekit/abi/wallet"
import {
  type Address,
  concat,
  decodeAbiParameters,
  encodeAbiParameters,
  type Hex,
  isAddressEqual,
  keccak256,
  pad,
  size,
  zeroAddress,
  zeroHash
} from "viem"
import { multicall } from "viem/actions"
import { getAction } from "viem/utils"
import {
  kernelCallPolicyPermissionsAbiParameter,
  kernelValidationInfoAbi
} from "./kernel/abi"
import { kernelEntryPoint } from "./kernel/constants"
import { resolveSliceWalletDeployment } from "./kernel/deploymentProfiles"
import { getKernelPermissionValidationId } from "./kernel/permission"
import { getSliceWalletRecoveryPermissionGenerations } from "./recovery"
import type {
  SliceKernelClient,
  SliceKernelPermissionData,
  SliceKernelPermissionState
} from "./types/kernel"
import type {
  SliceTimelockPolicyParameters,
  SliceWalletRecoveryGeneration,
  SliceWalletRecoveryGuardians
} from "./types/recovery"

/** ScopedCallPolicy's `Status`: 0 is an id it never installed. */
const callPolicyUnused = 0

/** TimelockPolicy's install data: legacy, or with the EntryPoint appended. */
const timelockInstallOf = (data: Hex) => {
  const legacy = [
    { type: "uint48" },
    { type: "uint48" },
    { type: "address" }
  ] as const
  if (size(data) === 96) {
    const [delay, expirationPeriod, guardian] = decodeAbiParameters(
      legacy,
      data
    )
    return {
      delay,
      entryPoint: kernelEntryPoint.address,
      expirationPeriod,
      guardian
    }
  }
  if (size(data) !== 128) return null
  const [delay, expirationPeriod, guardian, entryPoint] = decodeAbiParameters(
    [...legacy, { type: "address" }],
    data
  )
  return { delay, entryPoint, expirationPeriod, guardian }
}

/**
 * Whether what a chain holds at a recovery permission's id is `permission`
 * itself: Kernel holds a permission there under the same policies, in
 * order, and signer, with no hook, and WeightedSigner and TimelockPolicy
 * keep the configuration it installs (its guardians, weights, threshold and
 * generation; its delay, expiry, timelock guardian and EntryPoint).
 *
 * Kernel binds no configuration to a permission id: whoever installs a
 * permission at an id the account hasn't used chooses its modules and
 * their settings, so a permission at a method's id with Slice's modules
 * may still hold someone else's guardians. Recovery setup also checks the call
 * policy's rules. No view shows Kernel's selector grants.
 */
export const isSliceWalletRecoveryPermissionHeld = ({
  held,
  permission
}: {
  held: SliceKernelPermissionState
  permission: SliceKernelPermissionData
}) => {
  const timelockPolicy = permission.policies.find(
    ({ kind }) => kind === "timelock"
  )
  const timelock =
    timelockPolicy === undefined ? null : timelockInstallOf(timelockPolicy.data)
  return (
    held.installed &&
    held.hook === undefined &&
    permission.hook === undefined &&
    held.policies.length === permission.policies.length &&
    permission.policies.every((policy, index) => {
      const address = held.policies[index]
      return address !== undefined && isAddressEqual(address, policy.address)
    }) &&
    isAddressEqual(held.signer, permission.signer.address) &&
    held.signerConfiguration === keccak256(permission.signer.data) &&
    (timelockPolicy === undefined ||
      (timelock !== null &&
        held.timelock !== undefined &&
        held.timelock.delay === timelock.delay &&
        held.timelock.expirationPeriod === timelock.expirationPeriod &&
        isAddressEqual(held.timelock.guardian, timelock.guardian) &&
        isAddressEqual(held.timelock.entryPoint, timelock.entryPoint)))
  )
}

/**
 * Where each generation of one recovery configuration stands for an account
 * on a chain, in one call: Kernel's own record of the permission, and what
 * each of its three modules keeps for its id.
 *
 * - `installed`: Kernel holds the permission, configured as this
 *   generation, including every required call rule.
 * - `foreign`: Kernel holds another permission at its id. This generation
 *   can't be installed there, and a change that names it as an earlier
 *   method uninstalls it where its modules are Slice's.
 * - `fresh`: no module ever held that id for the account, so it can be
 *   installed: ScopedCallPolicy's status is unused, the timelock has no
 *   configuration and the guardians' signer no signer.
 * - `retired`: installed once and removed, or left behind by a removal
 *   whose cleanup failed. ScopedCallPolicy refuses a removed id for good, and the
 *   timelock and the signer refuse one they still hold.
 *
 * An account without code there has installed nothing: every generation
 * reads fresh, and what its creation will install is the caller's to know.
 */
export const readSliceWalletRecoveryGenerations = async ({
  account,
  chainId,
  client,
  factoryVersion,
  recoveryGuardians,
  recoveryTimelock
}: {
  account: Address
  chainId: number
  client: SliceKernelClient
  factoryVersion?: string
  recoveryGuardians: SliceWalletRecoveryGuardians
  recoveryTimelock?: SliceTimelockPolicyParameters
}): Promise<SliceWalletRecoveryGeneration[]> => {
  const deployment = resolveSliceWalletDeployment({ chainId, factoryVersion })
  const { contracts } = deployment.manifest
  const permissions = getSliceWalletRecoveryPermissionGenerations({
    chainId,
    factoryVersion: deployment.profile.id,
    recoveryGuardians,
    ...(recoveryTimelock === undefined ? {} : { recoveryTimelock })
  })
  // Generations differ only in the signer salt, so decode the shared rules once.
  const policy = permissions[0]?.policies.find(({ kind }) => kind === "call")
  if (!policy) throw new Error("Missing recovery call policy.")
  const [calls] = decodeAbiParameters(
    [kernelCallPolicyPermissionsAbiParameter],
    policy.data
  )
  const { components } = kernelCallPolicyPermissionsAbiParameter
  const rules = calls.map(
    ({ callType, target, selector, valueLimit, rules }) => ({
      hash: keccak256(concat([callType, target, selector])),
      encoded: encodeAbiParameters(
        [components[3], components[4]],
        [valueLimit, rules]
      )
    })
  )
  const moduleReads = 6
  const readsPerGeneration = moduleReads + rules.length
  const results = await getAction(
    client,
    multicall,
    "multicall"
  )({
    allowFailure: true,
    // One call, at one block: never split into several.
    batchSize: 0,
    contracts: permissions.flatMap(({ id }) => {
      const moduleId = pad(id, { dir: "right", size: 32 })
      return [
        {
          abi: kernelValidationInfoAbi,
          address: account,
          args: [getKernelPermissionValidationId(id)],
          functionName: "validationInfo"
        },
        {
          abi: scopedCallPolicyAbi,
          address: contracts.scopedCallPolicy.address,
          args: [moduleId, account],
          functionName: "status"
        },
        {
          abi: timelockPolicyAbi,
          address: contracts.timelockPolicy.address,
          args: [moduleId, account],
          functionName: "timelockConfig"
        },
        {
          abi: weightedSignerAbi,
          address: contracts.weightedSigner.address,
          args: [moduleId, account],
          functionName: "weightedStorage"
        },
        {
          abi: weightedSignerAbi,
          address: contracts.weightedSigner.address,
          args: [moduleId, account],
          functionName: "configurationHash"
        },
        {
          abi: timelockPolicyAbi,
          address: contracts.timelockPolicy.address,
          args: [moduleId, account],
          functionName: "configuredEntryPoint"
        },
        ...rules.map(
          ({ hash }) =>
            ({
              abi: scopedCallPolicyAbi,
              address: policy.address,
              args: [moduleId, hash, account],
              functionName: "encodedPermissions"
            }) as const
        )
      ] as const
    })
  })
  const read = (generation: number, offset: number) =>
    results[generation * readsPerGeneration + offset]
  // An account without code answers no view: it has installed nothing.
  const deployed = permissions.some(
    (_, generation) => read(generation, 0)?.status === "success"
  )
  return permissions.map((permission, generation) => {
    const validation = read(generation, 0)
    const status = read(generation, 1)
    const timelock = read(generation, 2)
    const signer = read(generation, 3)
    const configuration = read(generation, 4)
    const entryPoint = read(generation, 5)
    if (
      status?.status !== "success" ||
      timelock?.status !== "success" ||
      signer?.status !== "success" ||
      configuration?.status !== "success" ||
      entryPoint?.status !== "success" ||
      (deployed && validation?.status !== "success")
    )
      throw new Error("The account's recovery settings could not be read.")
    let callsMatch = true
    for (const [index, rule] of rules.entries()) {
      const result = read(generation, moduleReads + index)
      if (result?.status !== "success")
        throw new Error("The account's recovery settings could not be read.")
      if (result.result !== rule.encoded) callsMatch = false
    }
    const info =
      validation?.status === "success"
        ? (validation.result as {
            installed: boolean
            policies: readonly Address[]
            scopedExecutionHook: Address
            signer: Address
          })
        : null
    const [delay, expirationPeriod, guardian, initialized] =
      timelock.result as readonly [number, number, Address, boolean]
    const signerConfiguration = configuration.result as Hex
    const held: SliceKernelPermissionState = {
      ...(info === null || isAddressEqual(info.scopedExecutionHook, zeroAddress)
        ? {}
        : { hook: info.scopedExecutionHook }),
      installed: info?.installed ?? false,
      policies: info?.policies ?? [],
      signer: info?.signer ?? zeroAddress,
      ...(signerConfiguration === zeroHash ? {} : { signerConfiguration }),
      ...(initialized
        ? {
            timelock: {
              delay,
              entryPoint: entryPoint.result as Address,
              expirationPeriod,
              guardian
            }
          }
        : {}),
      unused:
        Number(status.result) === callPolicyUnused &&
        !initialized &&
        (signer.result as readonly [number, number, Address])[0] === 0
    }
    return {
      generation,
      permissionId: permission.id,
      state: held.installed
        ? callsMatch &&
          isSliceWalletRecoveryPermissionHeld({ held, permission })
          ? "installed"
          : "foreign"
        : held.unused
          ? "fresh"
          : "retired"
    }
  })
}

/**
 * The generation one setup installs on every chain it runs on: the lowest
 * that every chain either holds already or has never used. One generation
 * for all of them keeps the permission id, and so the signed change, the
 * same everywhere. Null when the configuration ran out of generations.
 */
export const selectSliceWalletRecoveryGeneration = (
  chains: readonly (readonly Pick<
    SliceWalletRecoveryGeneration,
    "generation" | "state"
  >[])[]
) => {
  const usable = (generation: number) =>
    chains.every((states) => {
      const state = states.find(
        (candidate) => candidate.generation === generation
      )?.state
      return state === "installed" || state === "fresh"
    })
  const [first] = chains
  return (
    first
      ?.map(({ generation }) => generation)
      .sort((left, right) => left - right)
      .find(usable) ?? null
  )
}
