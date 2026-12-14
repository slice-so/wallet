import { isAddressEqual } from "viem"
import { parseSliceWalletAccountTargetRecovery } from "./protocol/accountTarget"
import {
  createRecoveryPermission,
  getSliceWalletRecoveryPermissionGeneration,
  isSliceWalletRecoveryPermissionHeld,
  type SliceWalletAccountTargetRecovery,
  sliceWalletKernelAddresses
} from "./protocol/index"
import type { SliceWalletAccountStateWithoutDigest } from "./types/rotation"

const uncovered = (): never => {
  throw new Error(
    "The account's state was read without a recovery method: read it through getSliceWalletAccountTargetScope."
  )
}

/**
 * The permission a target's recovery method installs on a chain: its
 * guardians at the generation its id names, under the recovery timelock.
 * Null where the id is no generation of its guardians.
 */
export const getSliceWalletAccountTargetRecoveryPermission = ({
  chainId,
  factoryVersion,
  method
}: {
  chainId: number
  factoryVersion?: string | undefined
  method: SliceWalletAccountTargetRecovery
}) => {
  const { permissionId, recoveryGuardians } =
    parseSliceWalletAccountTargetRecovery(method)
  const profile = factoryVersion === undefined ? {} : { factoryVersion }
  const generation = getSliceWalletRecoveryPermissionGeneration({
    chainId,
    ...profile,
    permissionId,
    recoveryGuardians
  })
  return generation === null
    ? null
    : createRecoveryPermission({
        chainId,
        ...profile,
        generation,
        recoveryGuardians
      })
}

/**
 * Whether a chain holds a permission at `permissionId` under Slice's
 * recovery modules, whatever their settings: its call policy and timelock,
 * then WeightedSigner, with no hook. A recovery method's uninstall calls
 * take it off.
 */
export const holdsSliceWalletRecoveryModules = (
  state: SliceWalletAccountStateWithoutDigest,
  permissionId: string
) => {
  const permission =
    state.permissions.get(permissionId.toLowerCase()) ?? uncovered()
  const [callPolicy, timelockPolicy, ...otherPolicies] = permission.policies
  return (
    permission.installed &&
    permission.hook === undefined &&
    callPolicy !== undefined &&
    timelockPolicy !== undefined &&
    otherPolicies.length === 0 &&
    isAddressEqual(callPolicy, sliceWalletKernelAddresses.scopedCallPolicy) &&
    isAddressEqual(timelockPolicy, sliceWalletKernelAddresses.timelockPolicy) &&
    isAddressEqual(permission.signer, sliceWalletKernelAddresses.weightedSigner)
  )
}

/**
 * Whether a chain holds `method` itself: a permission at its id configured
 * as the method installs it (`isSliceWalletRecoveryPermissionHeld`). Kernel
 * binds no configuration to an id, so a permission there with other
 * guardians or another timelock is not the method, whoever installed it.
 * Nor is one whose id is no generation of the method's guardians: nothing
 * tells what it should hold.
 */
export const holdsSliceWalletRecoveryMethod = ({
  factoryVersion,
  method,
  state
}: {
  factoryVersion?: string | undefined
  method: SliceWalletAccountTargetRecovery
  state: SliceWalletAccountStateWithoutDigest
}) => {
  const held =
    state.permissions.get(method.permissionId.toLowerCase()) ?? uncovered()
  const permission = getSliceWalletAccountTargetRecoveryPermission({
    chainId: state.chainId,
    factoryVersion,
    method
  })
  return (
    permission !== null &&
    isSliceWalletRecoveryPermissionHeld({ held, permission })
  )
}
