import {
  type Address,
  createPublicClient,
  type EIP1193Provider,
  getAddress,
  isAddress,
  isAddressEqual,
  type LocalAccount
} from "viem"
import { loadSliceWalletAccountActivity } from "../accountActivity"
import {
  buildRecoveryPermissionInitConfig,
  createSliceWalletRecoveryGuardians,
  type SliceKernelInstall,
  type SliceWalletLeanSphincsSigner,
  type SliceWalletRecoveryGuardians
} from "../protocol/index"
import {
  resolveSliceWalletDeployment,
  sliceWalletCurrentDeploymentProfileId
} from "../protocol/kernel"
import { parseSliceWalletRecoveryCode } from "../recoveryCode"
import { recoveryCreationOwners } from "../recoveryCreation"
import {
  assertSliceWalletAccountCreation,
  getSliceWalletAccountCreation
} from "../rotation/creation"
import type {
  CreateSliceWalletRecoveryRuntimeParameters,
  SliceWalletRecoveryAccount,
  SliceWalletRecoveryAccountCreation,
  SliceWalletRecoveryUnlock
} from "../types/recoveryRuntime"
import { enumerateSliceWalletRecoveryCodeAccounts } from "./accounts"
import { readSliceWalletRecoveryRoots } from "./chain"
import { findSliceWalletRecoveryPhraseAccounts } from "./chainLookup"
import { readSliceWalletRecoveryContext } from "./context"
import { createSliceWalletRecoveryNotice } from "./flow"
import { createSliceWalletRecoveryRuntime } from "./runtime"

type UnlockParameters = Omit<
  CreateSliceWalletRecoveryRuntimeParameters,
  "source"
> & {
  allowedChainIds: readonly number[]
  /** Lists every derived account, not only the first and those in use. */
  showAll?: boolean
}

/** The account a key opens on: its own, else the first it lists. */
const defaultAccount = (
  accounts: readonly SliceWalletRecoveryAccount[],
  account: Address,
  accountIndex: number
) =>
  accounts.find((row) => row.accountIndex === accountIndex) ??
  accounts[0] ?? { account, accountIndex }

/**
 * Unlocks a recovery key in this browser. The key stays in the returned
 * closure: it is never persisted, and no request carries it. `leanSphincs`,
 * the leanSPHINCS signer, derives and signs with its leanSPHINCS key. The
 * key only signs; `payer`, a key the host keeps in the page, sends every
 * transaction.
 */
export const unlockSliceWalletRecoveryKey = async ({
  allowedChainIds,
  leanSphincs,
  payer,
  recoveryCode,
  showAll = false,
  ...runtime
}: UnlockParameters & {
  leanSphincs: SliceWalletLeanSphincsSigner
  payer: LocalAccount
  recoveryCode: string
}): Promise<SliceWalletRecoveryUnlock> => {
  const parsed = parseSliceWalletRecoveryCode(recoveryCode)
  if (!allowedChainIds.includes(parsed.chainId)) {
    throw new Error(`Recovery is not enabled for chain ${parsed.chainId}.`)
  }
  const accounts = await enumerateSliceWalletRecoveryCodeAccounts({
    batchFetch: runtime.connect(parsed.chainId).batchFetch,
    recoveryCode,
    showAll
  })
  const opened = defaultAccount(accounts, parsed.account, parsed.accountIndex)
  return {
    accounts,
    activate: (selection = opened) =>
      createSliceWalletRecoveryRuntime({
        ...runtime,
        source: {
          accountIndex: selection.accountIndex,
          allowedChainIds,
          kind: "code",
          leanSphincs,
          payer,
          recoveryCode
        }
      }),
    chainId: parsed.chainId,
    defaultAccount: opened,
    signer: "key"
  }
}

/**
 * An account address as a person typed or pasted it: 40 hex digits after
 * `0x`. One written in mixed case carries its own checksum, which catches a
 * mistyped character; all lower or upper case has none to check.
 */
export const parseSliceWalletRecoveryAccountAddress = (value: string) => {
  const typed = value.trim()
  if (!isAddress(typed, { strict: false }))
    throw createSliceWalletRecoveryNotice(
      "That isn’t an account address. It starts with 0x and has 40 more letters and numbers."
    )
  const body = typed.slice(2)
  if (
    body !== body.toLowerCase() &&
    body !== body.toUpperCase() &&
    !isAddress(typed, { strict: true })
  )
    throw createSliceWalletRecoveryNotice(
      "That address has a typo. Copy it again and paste it whole."
    )
  return getAddress(typed)
}

/**
 * The guardian sets a wallet may hold an account's recovery with: alone,
 * or with `others`, every wallet counting the same as Slice ID sets them
 * up. How many of them are needed isn't something a person always
 * remembers, and the chain tells: one candidate per possible number.
 */
export const getSliceWalletRecoveryWalletCandidates = ({
  others = [],
  wallet
}: {
  /** The account's other recovery wallets, as typed. */
  others?: readonly Address[]
  wallet: Address
}): SliceWalletRecoveryGuardians[] => {
  const keys = [wallet, ...others].map((address) => ({
    address,
    kind: "wallet" as const
  }))
  return keys.map((_key, index) =>
    createSliceWalletRecoveryGuardians({ keys, threshold: index + 1 })
  )
}

/** How an account was created, once something checks that it derives it. */
type KnownCreation = {
  accountIndex: number
  /** Throws where the creation doesn't derive the account. */
  assertDerives: () => void
  factoryVersion: string
  initConfig: readonly SliceKernelInstall[]
}

/**
 * Which of `candidates` is the account's recovery on some chain, the first in
 * order: each chain is asked directly, once per candidate. Null when none is
 * anywhere. `createdWithRecovery` says whether its creation installs them, and
 * is null where the creation isn't known or doesn't derive the account.
 */
const findAccountRecovery = async ({
  account,
  allowedChainIds,
  authorizationChainId,
  candidates,
  connect,
  creation
}: {
  account: Address
  allowedChainIds: readonly number[]
  authorizationChainId: number
  candidates: readonly SliceWalletRecoveryGuardians[]
  connect: UnlockParameters["connect"]
  creation?: KnownCreation
}) => {
  // Without its creation, the account opens where it is deployed, under the
  // root it holds there, and that one read of each chain says where it has
  // code; a chain it missed tells nothing either way.
  const roots =
    creation === undefined
      ? await readSliceWalletRecoveryRoots({
          account,
          chainIds: allowedChainIds,
          connect
        })
      : null
  const factoryVersion = resolveSliceWalletDeployment({
    chainId: authorizationChainId,
    factoryVersion:
      creation?.factoryVersion ??
      (roots?.find((root) => root?.profile)?.profile ||
        sliceWalletCurrentDeploymentProfileId)
  }).profile.id
  /** Whether the account's creation installs `guardians`; null when unknown. */
  const createdWith = async (guardians: SliceWalletRecoveryGuardians) => {
    if (creation === undefined) return null
    try {
      const { initConfig } = await buildRecoveryPermissionInitConfig({
        chainId: authorizationChainId,
        factoryVersion,
        recoveryGuardians: guardians
      })
      creation.assertDerives()
      return initConfig.every((install) =>
        creation.initConfig.some(
          (candidate) =>
            candidate.moduleType === install.moduleType &&
            isAddressEqual(candidate.module, install.module) &&
            candidate.moduleData.toLowerCase() ===
              install.moduleData.toLowerCase() &&
            candidate.internalData.toLowerCase() ===
              install.internalData.toLowerCase()
        )
      )
    } catch {
      // A creation that doesn't derive the account tells nothing about it.
      return null
    }
  }
  const chains = allowedChainIds.map((chainId, index) => {
    const network = connect(chainId)
    const publicClient = createPublicClient({
      chain: network.chain,
      transport: network.transport
    })
    return {
      chain: network.chain,
      chainId,
      // Read once for every candidate; a chain that doesn't answer is
      // skipped, and tells nothing either way.
      deployed:
        roots === null
          ? publicClient.getCode({ address: account }).then(
              (code) => code !== undefined && code !== "0x",
              () => null
            )
          : Promise.resolve(roots[index]?.deployed ?? null),
      publicClient,
      signerModule: resolveSliceWalletDeployment({ chainId, factoryVersion })
        .manifest.contracts.weightedSigner.address
    }
  })
  let unread = 0
  for (const guardians of candidates) {
    const createdWithRecovery = await createdWith(guardians)
    const found = await Promise.all(
      chains.map(async (chain) => {
        const deployed = await chain.deployed
        if (deployed === null) return null
        return readSliceWalletRecoveryContext({
          account,
          chain,
          createdWithRecovery,
          deployed,
          expectedGuardians: guardians,
          factoryVersion,
          requestKeys: []
        }).catch(() => null)
      })
    )
    unread = found.filter((standing) => standing === null).length
    const at = found.findIndex((standing) => standing?.kind === "recoverable")
    const chain = chains[at]
    if (chain === undefined) continue
    const [activity] = await loadSliceWalletAccountActivity([account], {
      batchFetch: connect(chain.chainId).batchFetch
    })
    return {
      chainId: chain.chainId,
      createdWithRecovery,
      guardians,
      opened: {
        account,
        accountIndex: creation?.accountIndex ?? 0,
        activity: activity as NonNullable<typeof activity>
      }
    }
  }
  // No chain answered: that nothing here recovers the account isn't known.
  if (unread === chains.length)
    throw new Error("The network could not be reached to read the account.")
  return null
}

/**
 * Opens one account's recovery with a connected wallet. The account is
 * given: typed, read from a link, or prefilled by a lookup, since nothing
 * on a chain lists the accounts a wallet guards. Each chain is asked,
 * directly and once per candidate, whether one of `candidates` (the wallet
 * alone, unless told otherwise) is the account's recovery there: the first
 * that is on some chain is what the recovery runs with. Null when none is
 * anywhere: this wallet doesn't recover that account, or the address isn't
 * a Slice ID account's. `creation`, when given and when it derives the
 * account, also lets recovery deploy it where it has no code yet. The
 * wallet only signs; `payer`, a key the host keeps in the page, sends every
 * transaction.
 */
export const unlockSliceWalletRecoveryWallet = async ({
  account: typed,
  allowedChainIds,
  candidates,
  creation,
  payer,
  provider,
  signerAddress,
  ...runtime
}: UnlockParameters & {
  account: Address
  /** Guardian sets to try, in order (`getSliceWalletRecoveryWalletCandidates`). */
  candidates?: readonly SliceWalletRecoveryGuardians[]
  /** How the account was created, when a lookup told. */
  creation?: SliceWalletRecoveryAccountCreation
  payer: LocalAccount
  provider: EIP1193Provider
  signerAddress: Address
}): Promise<SliceWalletRecoveryUnlock | null> => {
  const account = getAddress(typed)
  const authorizationChainId = runtime.authorizations.chainId
  const found = await findAccountRecovery({
    account,
    allowedChainIds,
    authorizationChainId,
    candidates:
      candidates ??
      getSliceWalletRecoveryWalletCandidates({ wallet: signerAddress }),
    connect: runtime.connect,
    ...(creation === undefined
      ? {}
      : {
          creation: {
            accountIndex: creation.accountIndex,
            assertDerives: () =>
              getSliceWalletAccountCreation({
                account,
                chainId: authorizationChainId,
                owners: recoveryCreationOwners(creation),
                factoryVersion: creation.factoryVersion,
                index: BigInt(creation.accountIndex),
                initConfig: creation.initConfig
              }),
            factoryVersion: creation.factoryVersion,
            initConfig: creation.initConfig
          }
        })
  })
  if (found === null) return null
  return {
    accounts: [found.opened],
    activate: () =>
      createSliceWalletRecoveryRuntime({
        ...runtime,
        source: {
          account,
          allowedChainIds,
          ...(creation === undefined || found.createdWithRecovery === null
            ? {}
            : { creation }),
          kind: "wallet",
          payer,
          provider,
          recoveryGuardians: found.guardians,
          signerAddress
        }
      }),
    chainId: found.chainId,
    defaultAccount: found.opened,
    signer: "wallet",
    signerAddress
  }
}

/**
 * Opens the recovery of the accounts a recovery phrase guards, found in the
 * chains' own logs (`findSliceWalletRecoveryPhraseAccounts`), so it works
 * with every Slice service gone. `unlocked` is null when the phrase is the
 * recovery of no account on the chains that were read; `unread` names the
 * ones whose RPC answered no log query. The phrase stays in the returned
 * closure and only signs; `payer`, a key the host keeps in the page, sends
 * every transaction. Where the account needs its other guardians too,
 * `approve` collects them.
 */
export const unlockSliceWalletRecoveryPhrase = async ({
  allowedChainIds,
  contracts,
  leanSphincs,
  payer,
  phrase,
  signal,
  ...runtime
}: UnlockParameters &
  Pick<
    Parameters<typeof findSliceWalletRecoveryPhraseAccounts>[0],
    "contracts"
  > & {
    leanSphincs: SliceWalletLeanSphincsSigner
    payer: LocalAccount
    phrase: string
    signal?: AbortSignal
  }): Promise<{
  unlocked: SliceWalletRecoveryUnlock | null
  unread: readonly number[]
}> => {
  const { accounts, unread } = await findSliceWalletRecoveryPhraseAccounts({
    chainIds: allowedChainIds,
    connect: runtime.connect,
    ...(contracts === undefined ? {} : { contracts }),
    leanSphincs,
    phrase,
    ...(signal === undefined ? {} : { signal })
  })
  const authorizationChainId = runtime.authorizations.chainId
  const reads = await Promise.allSettled(
    accounts.map(async ({ account, creation, guardianSets, recoverySeed }) => {
      const found = await findAccountRecovery({
        account,
        allowedChainIds,
        authorizationChainId,
        // A log says a set was installed, never that it still is: the latest
        // that some chain holds now is the account's.
        candidates: [...guardianSets].reverse(),
        connect: runtime.connect,
        ...(creation === undefined
          ? {}
          : {
              creation: {
                accountIndex: creation.accountIndex,
                assertDerives: () =>
                  assertSliceWalletAccountCreation({
                    account,
                    chainId: authorizationChainId,
                    creation
                  }),
                factoryVersion: creation.factoryVersion,
                initConfig: creation.initConfig
              }
            })
      })
      return found === null ? null : { ...found, creation, recoverySeed }
    })
  )
  signal?.throwIfAborted()
  const live = reads.flatMap((read) =>
    read.status === "fulfilled" && read.value !== null ? [read.value] : []
  )
  const [first] = live
  if (first === undefined) {
    const failed = reads.find((read) => read.status === "rejected")
    if (failed !== undefined) throw failed.reason
    return { unlocked: null, unread }
  }
  return {
    unlocked: {
      accounts: live.map(({ opened }) => opened),
      activate: (selection = first.opened) => {
        const chosen = live.find(({ opened }) =>
          isAddressEqual(opened.account, selection.account)
        )
        if (chosen === undefined)
          throw new Error("The recovery phrase doesn't recover that account.")
        return createSliceWalletRecoveryRuntime({
          ...runtime,
          source: {
            account: chosen.opened.account,
            allowedChainIds,
            ...(chosen.creation === undefined
              ? {}
              : { creation: chosen.creation }),
            kind: "phrase",
            leanSphincs,
            payer,
            recoveryGuardians: chosen.guardians,
            recoverySeed: chosen.recoverySeed
          }
        })
      },
      chainId: first.chainId,
      defaultAccount: first.opened,
      signer: "key"
    },
    unread
  }
}
