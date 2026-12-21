import { describe, expect, it, spyOn } from "bun:test"
import { weightedSignerAbi, weightedValidatorAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  type Chain,
  concat,
  createPublicClient,
  custom,
  encodeAbiParameters,
  encodeEventTopics,
  encodeFunctionData,
  type Hex,
  hexToBigInt,
  numberToHex,
  type PublicClient,
  padHex,
  parseAbi
} from "viem"
import { base, mainnet } from "viem/chains"
import {
  buildRecoveryPermissionInitConfig,
  createSliceWalletRecoveryKeyGuardians,
  getSliceWalletRecoveryGuardianId,
  normalizeSliceWalletRecoveryGuardians,
  type SliceWalletRecoveryGuardians
} from "../protocol/index"
import { resolveSliceWalletDeployment } from "../protocol/kernel"
import { getKernelStakerFactoryArgs } from "../protocol/kernel/factory"
import {
  getTestLeanSphincsSigner,
  testOwnerKey
} from "../protocol/test/testOwnerKey"
import { createSliceWalletRecoveryCodeSigner } from "../recoveryCodeKeys"
import { deriveSliceWalletRecoveryPhraseSeed } from "../recoveryPhrase"
import { getSliceWalletAccountCreation } from "../rotation/creation"
import {
  findSliceWalletRecoveryPhraseAccounts,
  readSliceWalletRecoveryCreation
} from "./chainLookup"

const phrase = `${"abandon ".repeat(23)}art`
const leanSphincs = getTestLeanSphincsSigner()
const credential = {
  credentialIdHash: `0x${"44".repeat(32)}` as const,
  publicKey: testOwnerKey(`0x04${"55".repeat(64)}`)
}
const friend = "0x3333333333333333333333333333333333333333"
const permissionId = `0x${"ab".repeat(32)}` as const

/** The phrase's guardian at a position, alone in its set. */
const guardiansAt = async (position: number) => {
  const recoverySeed = await deriveSliceWalletRecoveryPhraseSeed(
    phrase,
    position
  )
  const { leanSphincsKey } = await createSliceWalletRecoveryCodeSigner({
    leanSphincs,
    recoverySeed
  })
  return {
    alone: createSliceWalletRecoveryKeyGuardians({
      leanSphincs: leanSphincsKey
    }),
    id: getSliceWalletRecoveryGuardianId({
      kind: "recovery-code",
      leanSphincs: leanSphincsKey
    }),
    recoverySeed
  }
}

const createdWith = async (
  recoveryGuardians: SliceWalletRecoveryGuardians | null,
  index = 0n
) =>
  getSliceWalletAccountCreation({
    chainId: base.id,
    credential,
    index,
    ...(recoveryGuardians === null
      ? {}
      : {
          initConfig: (
            await buildRecoveryPermissionInitConfig({
              chainId: base.id,
              recoveryGuardians
            })
          ).initConfig
        })
  })

type Log = { address: Address; data: Hex; topics: Hex[] }
type Transaction = { block: bigint; hash: Hex; input: Hex; logs: Log[] }

const { weightedSigner, weightedValidator } = resolveSliceWalletDeployment({
  chainId: base.id
}).manifest.contracts

/** What WeightedSigner logs as an account installs `set`. */
const installLogs = (
  kernel: Address,
  { guardians, threshold }: SliceWalletRecoveryGuardians
): Log[] => [
  ...guardians.map(({ address: signer, weight }) => ({
    address: weightedSigner.address,
    data: encodeAbiParameters([{ type: "uint24" }], [weight]),
    topics: encodeEventTopics({
      abi: weightedSignerAbi,
      args: { id: permissionId, kernel, signer },
      eventName: "SignerAdded"
    }) as Hex[]
  })),
  {
    address: weightedSigner.address,
    data: encodeAbiParameters(
      [{ type: "bytes32" }, { type: "uint24" }, { type: "uint24" }],
      [
        `0x${"cd".repeat(32)}`,
        threshold,
        guardians.reduce((total, { weight }) => total + weight, 0)
      ]
    ),
    topics: encodeEventTopics({
      abi: weightedSignerAbi,
      args: { id: permissionId, kernel },
      eventName: "ConfigurationInstalled"
    }) as Hex[]
  }
]

/** What WeightedValidator logs as an account is created with one owner. */
const ownerLog = (kernel: Address): Log => ({
  address: weightedValidator.address,
  data: encodeAbiParameters([{ type: "uint24" }], [1]),
  topics: encodeEventTopics({
    abi: weightedValidatorAbi,
    args: { kernel, owner: friend },
    eventName: "OwnerAdded"
  }) as Hex[]
})

/** A chain that answers log queries, at most `maxBlocks` at a time. */
const createChain = (
  chain: Chain,
  transactions: readonly Transaction[],
  { maxBlocks = null as bigint | null } = {}
) => {
  const requests: string[] = []
  const ranges: bigint[] = []
  const request = async ({
    method,
    params
  }: {
    method: string
    params?: unknown
  }) => {
    requests.push(JSON.stringify({ method, params }))
    const [input] = (params ?? []) as [never]
    const find = () => {
      const transaction = transactions.find(({ hash }) => hash === input)
      if (transaction === undefined) throw new Error("No such transaction.")
      return transaction
    }
    const toLogs = ({ block, hash, logs }: Transaction) =>
      logs.map((log, index) => ({
        ...log,
        blockHash: padHex("0x01"),
        blockNumber: numberToHex(block),
        logIndex: numberToHex(index),
        removed: false,
        transactionHash: hash,
        transactionIndex: "0x0"
      }))
    switch (method) {
      case "eth_getBlockByNumber":
        return {
          timestamp: numberToHex(chain.id === base.id ? 100 : 200),
          transactions: []
        }
      case "eth_blockNumber":
        return numberToHex(head)
      case "eth_getLogs": {
        const filter = input as {
          address: Address[]
          fromBlock: Hex
          toBlock: Hex
          topics: (Hex | Hex[] | null)[]
        }
        const from = hexToBigInt(filter.fromBlock)
        const to = hexToBigInt(filter.toBlock)
        if (maxBlocks !== null && to - from + 1n > maxBlocks)
          throw Object.assign(new Error("Block range is too wide."), {
            code: -32602
          })
        ranges.push(to - from + 1n)
        return transactions
          .filter(({ block }) => block >= from && block <= to)
          .flatMap(toLogs)
          .filter(
            ({ address, topics }) =>
              filter.address.some(
                (candidate) => candidate.toLowerCase() === address.toLowerCase()
              ) &&
              filter.topics.every((topic, index) =>
                topic === null
                  ? true
                  : [topic].flat().some((value) => value === topics[index])
              )
          )
      }
      case "eth_getTransactionReceipt": {
        const transaction = find()
        return {
          blockNumber: numberToHex(transaction.block),
          logs: toLogs(transaction),
          status: "0x1",
          transactionHash: transaction.hash
        }
      }
      case "eth_getTransactionByHash":
        return { hash: find().hash, input: find().input }
      default:
        throw new Error(`Unexpected ${method}.`)
    }
  }
  return {
    chain,
    ranges,
    requests,
    transport: custom({ request }, { retryCount: 0 })
  }
}

/** The block each chain's modules were deployed at. */
const start = 30_000_000n
const head = start + 60_000n
const hashOf = (byte: string): Hex => `0x${byte.repeat(32)}`

/** The deployment as an operation carries it, inside a bundler's transaction. */
const bundled = ({
  factory,
  factoryData
}: {
  factory: Address
  factoryData: Hex
}) => {
  const { staker } = resolveSliceWalletDeployment({ chainId: base.id })
  if (staker === null) throw new Error("Base has a Staker.")
  const args = getKernelStakerFactoryArgs({ factory, factoryData, staker })
  return encodeFunctionData({
    abi: parseAbi(["function handle(bytes initCode, uint256 deadline)"]),
    args: [concat([args.factory, args.factoryData]), 7n],
    functionName: "handle"
  })
}

const find = (chains: readonly ReturnType<typeof createChain>[]) =>
  findSliceWalletRecoveryPhraseAccounts({
    chainIds: chains.map(({ chain }) => chain.id),
    connect: (chainId) => {
      const found = chains.find(({ chain }) => chain.id === chainId)
      if (found === undefined) throw new Error(`No chain ${chainId}.`)
      return { ...found, batchFetch: async () => [] }
    },
    contracts: () => ({
      weightedSigner: { ...weightedSigner, deploymentBlock: Number(start) },
      weightedValidator: {
        ...weightedValidator,
        deploymentBlock: Number(start)
      }
    }),
    leanSphincs,
    phrase
  })

describe("a recovery phrase's accounts, from the chains' logs", () => {
  it("skips a 17-signer install and keeps reading the chain", async () => {
    const { alone } = await guardiansAt(0)
    const { account } = await createdWith(alone)
    const guardians = [
      ...alone.guardians,
      ...Array.from({ length: 16 }, (_, i) => ({
        address: numberToHex(i + 1, { size: 20 }),
        weight: 1
      }))
    ]
    const result = await find([
      createChain(base, [
        {
          block: start,
          hash: hashOf("01"),
          input: "0x",
          logs: installLogs(friend, { guardians, threshold: 1 })
        },
        {
          block: start + 1n,
          hash: hashOf("02"),
          input: "0x",
          logs: installLogs(account, alone)
        }
      ])
    ])
    expect(result.unread).toEqual([])
    expect(result.accounts.map((row) => row.account)).toEqual([account])
  })

  it("bounds receipts and distinct sets while retaining the first and latest", async () => {
    const { id } = await guardiansAt(0)
    const chain = createChain(
      base,
      Array.from({ length: 40 }, (_, i) => ({
        block: start + BigInt(i),
        hash: numberToHex(i, { size: 32 }),
        input: "0x" as const,
        logs: installLogs(friend, {
          guardians: [{ address: id, weight: i + 1 }],
          threshold: i + 1
        })
      }))
    )
    const { accounts } = await find([chain])
    expect(
      chain.requests.filter((r) => r.includes("eth_getTransactionReceipt"))
    ).toHaveLength(16)
    expect(accounts[0]?.guardianSets.map((set) => set.threshold)).toEqual([
      1, 34, 35, 36, 37, 38, 39, 40
    ])
    expect(chain.requests.some((r) => r.includes("eth_getBlockByNumber"))).toBe(
      false
    )
  })

  it("orders competing accounts by install time across chains", async () => {
    const { alone } = await guardiansAt(0)
    const { account } = await createdWith(alone)
    const result = await find([
      createChain(mainnet, [
        {
          block: start,
          hash: hashOf("03"),
          input: "0x",
          logs: installLogs(friend, alone)
        }
      ]),
      createChain(base, [
        {
          block: start + 1n,
          hash: hashOf("04"),
          input: "0x",
          logs: installLogs(account, alone)
        }
      ])
    ])
    expect(result.accounts.map((row) => row.account)).toEqual([account, friend])
  })

  it("stops after 32 deployment selectors", async () => {
    const creation = await createdWith(null)
    const client = createPublicClient({
      chain: base,
      transport: createChain(base, []).transport
    }) as PublicClient
    const read = (count: number) =>
      readSliceWalletRecoveryCreation({
        account: creation.account,
        chainId: base.id,
        client,
        data: `0x${creation.factoryData.slice(2, 10).repeat(count)}${creation.factoryData.slice(2)}`
      })
    expect(await read(31)).toMatchObject(creation)
    expect(await read(32)).toBeNull()
  })

  it("finds an account, its whole guardian set and the creation its deployment carried", async () => {
    const { id, recoverySeed } = await guardiansAt(0)
    const set = normalizeSliceWalletRecoveryGuardians({
      guardians: [
        { address: id, weight: 2 },
        { address: friend, weight: 1 }
      ],
      threshold: 2
    })
    const creation = await createdWith(set)
    const onBase = createChain(
      base,
      [
        {
          block: start + 50_000n,
          hash: hashOf("a1"),
          input: bundled(creation),
          logs: [
            ownerLog(creation.account),
            ...installLogs(creation.account, set),
            // Another account in the same bundle.
            ...installLogs(friend, {
              guardians: [{ address: friend, weight: 1 }],
              threshold: 1
            })
          ]
        }
      ],
      { maxBlocks: 10_000n }
    )
    const onEthereum = createChain(mainnet, [])
    const found = await find([onEthereum, onBase])
    expect(found.unread).toEqual([])
    expect(found.accounts).toHaveLength(1)
    expect(found.accounts[0]).toMatchObject({
      account: creation.account,
      creation: {
        ...creation,
        accountIndex: 0
      },
      guardianSets: [set],
      recoverySeed
    })
    // One query where the RPC takes the whole range; else in the widest it does.
    expect(onEthereum.ranges).toEqual([head - start + 1n])
    expect(Math.max(...onBase.ranges.map(Number))).toBe(10_000)
    // Only the guardians' ids are asked about.
    for (const request of [...onBase.requests, ...onEthereum.requests]) {
      expect(request).not.toContain("abandon")
      expect(request).not.toContain(recoverySeed.slice(2))
    }
  })

  it("finds a phrase set since the creation, and the creation from the transaction that deployed the account", async () => {
    const first = await guardiansAt(0)
    const creation = await createdWith(null)
    const later = normalizeSliceWalletRecoveryGuardians({
      guardians: [
        { address: first.id, weight: 1 },
        { address: friend, weight: 1 }
      ],
      threshold: 2
    })
    const { accounts } = await find([
      createChain(base, [
        {
          block: start + 10n,
          hash: hashOf("b1"),
          input: creation.factoryData,
          logs: [ownerLog(creation.account)]
        },
        {
          block: start + 20n,
          hash: hashOf("b2"),
          input: "0x1234",
          logs: installLogs(creation.account, first.alone)
        },
        {
          block: start + 30n,
          hash: hashOf("b3"),
          input: "0x5678",
          logs: installLogs(creation.account, later)
        }
      ])
    ])
    expect(accounts).toHaveLength(1)
    expect(accounts[0]?.guardianSets).toEqual([first.alone, later])
    expect(accounts[0]?.creation).toMatchObject({ ...creation, initConfig: [] })
  })

  it("looks twenty positions past the last one found", async () => {
    const [early, late] = await Promise.all([guardiansAt(5), guardiansAt(25)])
    const creations = await Promise.all([
      createdWith(early.alone),
      createdWith(late.alone, 1n)
    ])
    const { accounts } = await find([
      createChain(
        base,
        creations.map((creation, index) => ({
          block: start + BigInt(index),
          hash: hashOf(`c${index}`),
          input: creation.factoryData,
          logs: installLogs(
            creation.account,
            [early.alone, late.alone][index] as SliceWalletRecoveryGuardians
          )
        }))
      )
    ])
    expect(accounts.map(({ account }) => account)).toEqual(
      creations.map(({ account }) => account)
    )
    expect(accounts[1]?.creation?.accountIndex).toBe(1)
  })

  it("names a chain whose RPC answers no log query and reads the others", async () => {
    const logged = spyOn(console, "error").mockImplementation(() => {})
    const { alone } = await guardiansAt(0)
    const creation = await createdWith(alone)
    try {
      const { accounts, unread } = await find([
        createChain(mainnet, [], { maxBlocks: 0n }),
        createChain(base, [
          {
            block: start,
            hash: hashOf("d1"),
            input: "0x",
            logs: installLogs(creation.account, alone)
          }
        ])
      ])
      expect(unread).toEqual([mainnet.id])
      // Its deployment isn't in the logs: it recovers where it lives.
      expect(accounts).toMatchObject([{ account: creation.account }])
      expect(accounts[0]).not.toHaveProperty("creation")
    } finally {
      logged.mockRestore()
    }
  })

  it("takes no creation that derives another account", async () => {
    const { alone } = await guardiansAt(0)
    const [creation, other] = await Promise.all([
      createdWith(alone),
      createdWith(alone, 1n)
    ])
    const client = createPublicClient({
      chain: base,
      transport: createChain(base, []).transport
    }) as PublicClient
    const read = (account: Address, data: Hex) =>
      readSliceWalletRecoveryCreation({
        account,
        chainId: base.id,
        client,
        data
      })
    expect(await read(creation.account, other.factoryData)).toBeNull()
    // Both in one transaction: the account's own is the one taken.
    expect(
      await read(
        creation.account,
        concat([other.factoryData, creation.factoryData])
      )
    ).toMatchObject(creation)
  })
})
