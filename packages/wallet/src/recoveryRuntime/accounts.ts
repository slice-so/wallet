import { loadSliceWalletAccountActivity } from "../accountActivity"
import {
  predictSliceWalletKernelAccountAddressFromInitConfig,
  resolveSliceWalletRecoveryAccount,
  type SliceKernelInstall
} from "../protocol/index"
import { parseSliceWalletRecoveryCode } from "../recoveryCode"
import { recoveryCreationOwners } from "../recoveryCreation"
import type { SliceWalletAccountActivity } from "../types/account"
import type {
  SliceWalletRecoveryAccount,
  SliceWalletRecoveryAccountEnumeration
} from "../types/recoveryRuntime"

/** The number of sibling accounts a recovery key can recover. */
export const sliceWalletRecoveryAccountCount = 32

const hasActivity = (activity: SliceWalletAccountActivity) => {
  const fields = [
    activity.code,
    activity.nativeBalance,
    ...Object.values(activity.tokenBalances)
  ]
  if (fields.some((field) => field.status === "unavailable")) return true
  return (
    (activity.code.status === "available" && activity.code.value !== null) ||
    (activity.nativeBalance.status === "available" &&
      BigInt(activity.nativeBalance.value) > 0n) ||
    Object.values(activity.tokenBalances).some(
      (balance) => balance.status === "available" && BigInt(balance.value) > 0n
    )
  )
}

const enumerate = async ({
  batchFetch,
  chainId,
  creation,
  factoryVersion,
  initConfig,
  showAll = false,
  tokens
}: SliceWalletRecoveryAccountEnumeration & {
  chainId: number
  creation: Parameters<typeof recoveryCreationOwners>[0]
  factoryVersion: string
  initConfig: readonly SliceKernelInstall[]
}): Promise<SliceWalletRecoveryAccount[]> => {
  const accounts = Array.from(
    { length: sliceWalletRecoveryAccountCount },
    (_, accountIndex) => ({
      account: predictSliceWalletKernelAccountAddressFromInitConfig({
        chainId,
        owners: recoveryCreationOwners(creation, accountIndex),
        factoryVersion,
        index: BigInt(accountIndex),
        initConfig
      }),
      accountIndex
    })
  )
  const activity = await loadSliceWalletAccountActivity(
    accounts.map(({ account }) => account),
    { batchFetch, ...(tokens === undefined ? {} : { tokens }) }
  )
  const rows = accounts.map(({ account, accountIndex }, index) => ({
    account,
    accountIndex,
    activity: activity[index]
  })) as SliceWalletRecoveryAccount[]
  return showAll
    ? rows
    : rows.filter(
        ({ accountIndex, activity: value }) =>
          accountIndex === 0 ||
          accountIndex === creation.accountIndex ||
          hasActivity(value)
      )
}

/**
 * The accounts a recovery key can recover: the first, the account named by the
 * backup, and every sibling with code or funds (or all of them with `showAll`).
 * The code carries the guardians its accounts were created with.
 */
export const enumerateSliceWalletRecoveryCodeAccounts = async ({
  recoveryCode,
  ...enumeration
}: SliceWalletRecoveryAccountEnumeration & { recoveryCode: string }) => {
  const payload = parseSliceWalletRecoveryCode(recoveryCode)
  const owners = recoveryCreationOwners(payload)
  // Siblings share the profile that made the code's account.
  const { factoryVersion, initConfig } =
    await resolveSliceWalletRecoveryAccount({
      account: payload.account,
      accountIndex: payload.accountIndex,
      chainId: payload.chainId,
      owners,
      index: BigInt(payload.accountIndex),
      ...(payload.initConfig === undefined
        ? {}
        : { initConfig: payload.initConfig }),
      recoveryGuardians: payload.recoveryGuardians
    })
  return enumerate({
    ...enumeration,
    creation: payload,
    chainId: payload.chainId,
    factoryVersion,
    initConfig
  })
}
