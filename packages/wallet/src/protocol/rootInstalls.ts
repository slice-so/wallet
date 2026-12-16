import {
  type Address,
  concat,
  type Hex,
  isAddressEqual,
  toFunctionSelector
} from "viem"
import { kernelModuleType } from "./kernel/constants"
import type { SliceKernelInstall } from "./types/kernel"

/** What the account runs to read its owners, and WeightedValidator to change them. */
const accountOwnersSelector = toFunctionSelector("accountOwners(address,bytes)")
/** Kernel answers it itself, so a fallback installed for it is never reached. */
const initializeSelector = toFunctionSelector(
  "initialize((uint256,address,bytes,bytes)[])"
)
/** How Kernel runs a fallback, appended to its selector. */
const fallbackCall = "0x00" as const
const fallbackDelegateCall = "0xff" as const
/** Kernel's scope of a hook that wraps one of the account's functions. */
const selectorHookScope = "0x03" as const

/**
 * The installs that make `rootValidator` (WeightedValidator) an account's
 * root, with `rootData`'s owners (`encodeSliceWalletRootInstallData`) in the
 * account's own storage, the only place they are:
 *
 * 1. the validator as the root, with no data: it keeps no owners itself;
 * 2. its `accountOwners` as a function of the account, run on the account's
 *    storage;
 * 3. that function's hook, which lets the validator and any reader call it;
 * 4. the owners, under a function Kernel answers itself, so it adds nothing
 *    else. Kernel makes this kind of install fail with its module, so no
 *    account is ever created without its owners.
 *
 * An account must keep them all: without the second or the third its root
 * answers no one and nothing restores it, and removing the fourth removes its
 * owners. One that leaves this root for another keeps the last three, so it
 * returns with the first alone, carrying the owners' data.
 */
export const getSliceWalletRootInstalls = ({
  rootData,
  rootValidator
}: {
  rootData: Hex
  rootValidator: Address
}) =>
  [
    {
      internalData: "0x",
      module: rootValidator,
      moduleData: "0x",
      moduleType: kernelModuleType.validator
    },
    {
      internalData: concat([accountOwnersSelector, fallbackDelegateCall]),
      module: rootValidator,
      moduleData: "0x",
      moduleType: kernelModuleType.fallback
    },
    {
      internalData: concat([selectorHookScope, accountOwnersSelector]),
      module: rootValidator,
      moduleData: "0x",
      moduleType: kernelModuleType.hook
    },
    {
      internalData: concat([initializeSelector, fallbackCall]),
      module: rootValidator,
      moduleData: rootData,
      moduleType: kernelModuleType.fallback
    }
  ] as const satisfies readonly SliceKernelInstall[]

/**
 * The root `packages` start with, when its installs are exactly
 * `getSliceWalletRootInstalls`': its validator, its owners' install data and
 * the installs after it. Null for any other start. Whether the validator is
 * Slice's is the caller's check.
 */
export const readSliceWalletRootInstalls = (
  packages: readonly SliceKernelInstall[]
) => {
  const rootValidator = packages[0]?.module
  const rootData = packages[3]?.moduleData
  if (rootValidator === undefined || rootData === undefined) return null
  const installs = getSliceWalletRootInstalls({ rootData, rootValidator })
  return installs.every((install, index) => {
    const given = packages[index]
    return (
      given !== undefined &&
      given.moduleType === install.moduleType &&
      isAddressEqual(given.module, install.module) &&
      given.moduleData.toLowerCase() === install.moduleData.toLowerCase() &&
      given.internalData.toLowerCase() === install.internalData.toLowerCase()
    )
  })
    ? { initConfig: packages.slice(installs.length), rootData, rootValidator }
    : null
}
