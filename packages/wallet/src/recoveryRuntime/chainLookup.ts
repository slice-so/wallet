import { weightedSignerAbi, weightedValidatorAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  createPublicClient,
  encodeFunctionData,
  getAbiItem,
  getAddress,
  type Hex,
  isAddressEqual,
  type PublicClient,
  parseEventLogs,
  toFunctionSelector
} from "viem"
import { assertSliceWalletFactoryArgs } from "../protocol/factoryValidation"
import { kernelFactoryAbi } from "../protocol/kernel/abi"
import {
  resolveSliceWalletDeployment,
  sliceWalletDeploymentProfiles
} from "../protocol/kernel/deploymentProfiles"
import { getSliceWalletSignerId } from "../protocol/ownerKey"
import {
  isSameSliceWalletRecoveryGuardians,
  normalizeSliceWalletRecoveryGuardians
} from "../protocol/recovery"
import { encodeSliceWalletSessionSigner } from "../protocol/sessionKey"
import type { SliceWalletContractDeployments } from "../protocol/types/chains"
import type { SliceWalletLeanSphincsSigner } from "../protocol/types/leanSphincs"
import { createSliceWalletRecoveryCodeSigner } from "../recoveryCodeKeys"
import { openRecoveryPhrase } from "../recoveryPhrase"
import type {
  CreateSliceWalletRecoveryRuntimeParameters,
  SliceWalletRecoveryDeployedCreation,
  SliceWalletRecoveryPhraseAccount
} from "../types/recoveryRuntime"

/** Unused positions in a row that end the search, as the registry's does. */
const positionGap = 20
/** Positions the first search covers: the gap, and the first few accounts. */
const firstPositions = positionGap + 4
/**
 * Accounts read for one position on one chain, the earliest first. Anyone can
 * name a guardian a chain has shown, so the logs may list accounts of others;
 * the one that showed it comes before them.
 */
const accountsPerPosition = 8
const installsPerChainAccount = 16
const setsPerAccount = 8
const selectorsPerTransaction = 32

/** The most blocks RPCs commonly answer one log query for, widest first. */
const blockSpans = [
  1_000_000n,
  100_000n,
  50_000n,
  10_000n,
  5_000n,
  2_000n,
  1_000n,
  500n
] as const

const signerAdded = getAbiItem({ abi: weightedSignerAbi, name: "SignerAdded" })
const ownerAdded = getAbiItem({ abi: weightedValidatorAbi, name: "OwnerAdded" })
const deploySelector = toFunctionSelector(
  getAbiItem({ abi: kernelFactoryAbi, name: "deploy" })
).slice(2)

/**
 * Every log `read` answers from `fromBlock` to `toBlock`: all the blocks in
 * one query where the RPC takes it, else in the widest span it answers.
 * With `first`, it stops at the earliest span that holds one.
 */
const readLogs = async <Log>({
  first = false,
  fromBlock,
  read,
  signal,
  toBlock
}: {
  first?: boolean
  fromBlock: bigint
  read: (range: { fromBlock: bigint; toBlock: bigint }) => Promise<Log[]>
  signal?: AbortSignal
  toBlock: bigint
}) => {
  const logs: Log[] = []
  let span = toBlock - fromBlock + 1n
  for (let at = fromBlock; at <= toBlock; ) {
    signal?.throwIfAborted()
    const end = at + span - 1n < toBlock ? at + span - 1n : toBlock
    try {
      logs.push(...(await read({ fromBlock: at, toBlock: end })))
      if (first && logs.length > 0) break
      at = end + 1n
    } catch (error) {
      const narrower = blockSpans.find((candidate) => candidate < span)
      if (narrower === undefined) throw error
      span = narrower
    }
  }
  return logs
}

type InstallDate = { time: bigint; chainId: number; index: number }
const compareInstall = (a: InstallDate, b: InstallDate) =>
  Number(a.time - b.time) || a.chainId - b.chainId || a.index - b.index

/** Where the modules that log guardians and owners are on a chain. */
type LoggingContracts = Pick<
  SliceWalletContractDeployments,
  "weightedSigner" | "weightedValidator"
>

const readLoggingContracts = (chainId: number): LoggingContracts =>
  resolveSliceWalletDeployment({ chainId }).manifest.contracts

/** A module's addresses, with the first block it can have logged at; null where it isn't deployed. */
const readModule = ({
  address,
  deploymentBlock,
  superseded
}: LoggingContracts[keyof LoggingContracts]) => {
  const deployments = [
    ...(deploymentBlock === null ? [] : [{ address, deploymentBlock }]),
    ...superseded
  ]
  if (deployments.length === 0) return null
  return {
    addresses: deployments.map((deployment) => deployment.address),
    fromBlock: BigInt(
      Math.min(...deployments.map((deployment) => deployment.deploymentBlock))
    )
  }
}

/**
 * The account's creation in a transaction's call data, whichever way it was
 * sent: in an operation's `initCode`, through SliceStaker, in a batch or
 * called directly. Each place the KernelFactory's `deploy` could start is
 * tried, and only one that derives the account counts.
 */
export const readSliceWalletRecoveryCreation = async ({
  account,
  chainId,
  client,
  data
}: {
  account: Address
  chainId: number
  client: PublicClient
  data: Hex
}): Promise<SliceWalletRecoveryDeployedCreation | null> => {
  const calldata = data.slice(2).toLowerCase()
  const factories = new Set(
    sliceWalletDeploymentProfiles.map(({ addresses }) => addresses.factory)
  )
  let matches = 0
  for (
    let at = calldata.indexOf(deploySelector);
    at !== -1 && matches < selectorsPerTransaction;
    at = calldata.indexOf(deploySelector, at + 1)
  ) {
    if (at % 2 !== 0) continue
    matches++
    const factoryData = `0x${calldata.slice(at)}` as const
    for (const factory of factories) {
      const creation = await assertSliceWalletFactoryArgs({
        account,
        chainId,
        client,
        factory,
        factoryData
      }).catch(() => null)
      if (creation === null) continue
      return {
        account: getAddress(account),
        accountIndex: creation.accountIndex,
        factory,
        // Re-encode only the validated call, without any trailing batch data.
        factoryData: encodeFunctionData({
          abi: kernelFactoryAbi,
          args: [creation.packages, BigInt(creation.accountIndex)],
          functionName: "deploy"
        }),
        factoryVersion: creation.factoryVersion,
        initConfig: creation.initConfig
      }
    }
  }
  return null
}

/**
 * The accounts a recovery phrase guards, or guarded, from each chain's own
 * logs: no Slice service is asked, so it works with all of them gone. The
 * phrase's guardian at each position is looked for among the signers the
 * guardians' module (WeightedSigner) logged since its deployment, and the
 * transaction that installed it names the whole set, so one set after the
 * account's creation counts as well.
 *
 * A log says a set was installed, not that it still is: the caller asks
 * each chain which of an account's `guardianSets` it holds now. An account
 * deployed nowhere, or one whose phrase no chain took yet, is in no log:
 * only the registry knows it.
 *
 * It needs RPCs that answer log queries; chains whose RPC doesn't are named
 * in `unread`, and the others are searched all the same. The phrase stays
 * here: only its guardians' ids are asked about.
 */
export const findSliceWalletRecoveryPhraseAccounts = async ({
  chainIds,
  connect,
  contracts = readLoggingContracts,
  leanSphincs,
  phrase,
  signal
}: {
  chainIds: readonly number[]
  connect: CreateSliceWalletRecoveryRuntimeParameters["connect"]
  /** Each chain's module deployments: the released ones by default. */
  contracts?: (chainId: number) => LoggingContracts
  leanSphincs: SliceWalletLeanSphincsSigner
  phrase: string
  signal?: AbortSignal
}): Promise<{
  accounts: SliceWalletRecoveryPhraseAccount[]
  unread: number[]
}> => {
  const seed = await openRecoveryPhrase(phrase)
  const guardians: { address: Address; recoverySeed: Hex }[] = []
  const chains = chainIds.map((chainId) => {
    const { chain, transport } = connect(chainId)
    return {
      chainId,
      client: createPublicClient({ chain, transport }) as PublicClient,
      head: null as bigint | null,
      searched: new Set<Address>(),
      unread: false
    }
  })
  type Chain = (typeof chains)[number]
  const found = new Map<
    Address,
    SliceWalletRecoveryPhraseAccount & {
      position: number
      installs: { chain: Chain; block: bigint; hash: Hex; index: number }[]
    }
  >()

  const searchChain = async (
    chain: Chain,
    positions: readonly { address: Address; recoverySeed: Hex }[]
  ) => {
    const { chainId, client } = chain
    const signerModule = readModule(contracts(chainId).weightedSigner)
    if (signerModule === null) return
    const { addresses, fromBlock } = signerModule
    chain.head ??= await client.getBlockNumber()
    const logs = await readLogs({
      fromBlock,
      read: (range) =>
        client.getLogs({
          address: addresses,
          args: { signer: positions.map(({ address }) => address) },
          event: signerAdded,
          strict: true,
          ...range
        }),
      signal,
      toBlock: chain.head
    })
    const seen = new Map<number, Set<Address>>()
    const grouped = new Map<
      Address,
      { log: (typeof logs)[number]; position: number; recoverySeed: Hex }[]
    >()
    for (const log of logs) {
      const { kernel, signer } = log.args
      const position = guardians.findIndex(({ address }) =>
        isAddressEqual(address, signer)
      )
      const guardian = guardians[position]
      if (guardian === undefined) continue
      const accounts = seen.get(position) ?? new Set()
      seen.set(position, accounts)
      if (!accounts.has(kernel) && accounts.size === accountsPerPosition)
        continue
      accounts.add(kernel)
      if (chain.searched.has(kernel)) continue
      const group = grouped.get(kernel) ?? []
      if (group.length === installsPerChainAccount) group.splice(1, 1)
      group.push({ log, position, recoverySeed: guardian.recoverySeed })
      grouped.set(kernel, group)
    }
    for (const [kernel, group] of grouped) {
      if (chain.searched.size)
        await new Promise<void>((resolve) => setTimeout(resolve, 0))
      chain.searched.add(kernel)
      for (const { log, position, recoverySeed } of group) {
        signal?.throwIfAborted()
        const { id } = log.args
        const receipt = await client.getTransactionReceipt({
          hash: log.transactionHash
        })
        const installed = parseEventLogs({
          abi: weightedSignerAbi,
          eventName: ["ConfigurationInstalled", "SignerAdded"],
          logs: receipt.logs
        }).filter(
          ({ address, args }) =>
            isAddressEqual(address, log.address) &&
            args.id === id &&
            isAddressEqual(args.kernel, kernel)
        )
        const configuration = installed.find(
          (event) => event.eventName === "ConfigurationInstalled"
        )
        if (configuration === undefined) continue
        let set: ReturnType<typeof normalizeSliceWalletRecoveryGuardians>
        try {
          set = normalizeSliceWalletRecoveryGuardians({
            guardians: installed.flatMap((event) =>
              event.eventName === "SignerAdded"
                ? [{ address: event.args.signer, weight: event.args.weight }]
                : []
            ),
            threshold: configuration.args.threshold
          })
        } catch {
          // WeightedSigner also accepts configurations outside Slice recovery.
          continue
        }
        const account = found.get(kernel) ?? {
          account: kernel,
          guardianSets: [],
          installs: [],
          position,
          recoverySeed
        }
        const sets = [...account.guardianSets]
        if (
          !sets.some((other) => isSameSliceWalletRecoveryGuardians(other, set))
        ) {
          if (sets.length === setsPerAccount) sets.splice(1, 1)
          sets.push(set)
        }
        found.set(kernel, {
          ...account,
          guardianSets: sets,
          installs: [
            ...account.installs,
            {
              block: log.blockNumber,
              chain,
              hash: log.transactionHash,
              index: log.logIndex
            }
          ]
        })
      }
    }
  }

  for (let next = firstPositions; guardians.length < next; ) {
    const start = guardians.length
    for (let position = start; position < next; position += 1) {
      signal?.throwIfAborted()
      const recoverySeed = await seed(position)
      const key = await createSliceWalletRecoveryCodeSigner({
        leanSphincs,
        recoverySeed
      })
      guardians.push({
        address: getSliceWalletSignerId(
          encodeSliceWalletSessionSigner(key.leanSphincsKey, key.verifier)
        ),
        recoverySeed
      })
    }
    const positions = guardians.slice(start)
    await Promise.all(
      chains.map(async (chain) => {
        if (chain.unread) return
        try {
          await searchChain(chain, positions)
        } catch (error) {
          signal?.throwIfAborted()
          console.error(`Chain ${chain.chainId}'s logs weren't read.`, error)
          chain.unread = true
        }
      })
    )
    next =
      Math.max(-1, ...[...found.values()].map(({ position }) => position)) +
      1 +
      positionGap
  }

  /** The account's creation, from the transaction that deployed it. */
  const findCreation = async (
    account: Address,
    { block, chain, hash }: { block: bigint; chain: Chain; hash: Hex }
  ) => {
    const { chainId, client } = chain
    const read = async (transaction: Hex) =>
      readSliceWalletRecoveryCreation({
        account,
        chainId,
        client,
        data: (await client.getTransaction({ hash: transaction })).input
      })
    // A phrase set since its creation was installed by a later transaction:
    // the root's first owner was logged by the one that deployed it.
    const created = await read(hash)
    if (created !== null) return created
    const validator = readModule(contracts(chainId).weightedValidator)
    if (validator === null) return null
    const [deployed] = await readLogs({
      first: true,
      fromBlock: validator.fromBlock,
      read: (range) =>
        client.getLogs({
          address: validator.addresses,
          args: { kernel: account },
          event: ownerAdded,
          strict: true,
          ...range
        }),
      signal,
      toBlock: block
    })
    return deployed === undefined ? null : read(deployed.transactionHash)
  }

  // Compare only the first valid install on each chain. Local block heights
  // are sufficient unless distinct accounts compete across networks.
  const accounts = [...found.values()]
  const times = new Map<string, Promise<bigint>>()
  const ordered = await Promise.all(
    accounts.map(async (row) => {
      const first = row.installs.filter(
        ({ chain }, index) =>
          row.installs.findIndex((other) => other.chain === chain) === index
      )
      const across = accounts.some(
        (other) =>
          other !== row &&
          other.position === row.position &&
          other.installs.some((install) =>
            first.some((candidate) => candidate.chain !== install.chain)
          )
      )
      const dates = await Promise.all(
        first.map(async ({ chain, block, index }) => {
          if (!across) return { time: block, index, chainId: chain.chainId }
          const key = `${chain.chainId}:${block}`
          const time =
            times.get(key) ??
            chain.client
              .getBlock({ blockNumber: block })
              .then((block) => block.timestamp)
          times.set(key, time)
          return { time: await time, index, chainId: chain.chainId }
        })
      )
      return {
        row,
        date: dates.reduce((a, b) => (compareInstall(a, b) <= 0 ? a : b))
      }
    })
  )
  ordered.sort(
    (a, b) => a.row.position - b.row.position || compareInstall(a.date, b.date)
  )
  return {
    accounts: await Promise.all(
      ordered.map(
        async ({ row: { account, guardianSets, installs, recoverySeed } }) => {
          let creation: SliceWalletRecoveryDeployedCreation | null = null
          for (const install of installs) {
            // Without it, the account recovers where it is deployed.
            creation = await findCreation(account, install).catch(() => null)
            signal?.throwIfAborted()
            if (creation !== null) break
          }
          return {
            account,
            ...(creation === null ? {} : { creation }),
            guardianSets,
            recoverySeed
          }
        }
      )
    ),
    unread: chains.flatMap(({ chainId, unread }) => (unread ? [chainId] : []))
  }
}
