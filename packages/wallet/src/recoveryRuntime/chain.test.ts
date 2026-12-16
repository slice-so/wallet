import { describe, expect, spyOn, test } from "bun:test"
import {
  type Address,
  concat,
  custom,
  decodeFunctionData,
  encodeFunctionResult,
  type Hex,
  isAddressEqual,
  multicall3Abi
} from "viem"
import { privateKeyToAccount } from "viem/accounts"
import { base, mainnet } from "viem/chains"
import { kernelRootAbi } from "../protocol/kernel/abi"
import {
  sliceWalletCurrentDeploymentProfileId,
  sliceWalletKernelV4Ep09R1DeploymentProfileId,
  sliceWalletRootValidators
} from "../protocol/kernel/deploymentProfiles"
import { getSliceWalletOwnerId } from "../protocol/ownerKey"
import { testOwnerKey } from "../protocol/test/testOwnerKey"
import { createRootChain } from "../test/rootChain"
import {
  connectSliceWalletRecoveryChain,
  pickSliceWalletRecoveryRootProfile,
  readSliceWalletRecoveryRoots
} from "./chain"

const account = "0x1000000000000000000000000000000000000001" as const
/** The owner's key: a passkey's, then a leanSPHINCS key. */
const publicKey = testOwnerKey(`0x04${"00".repeat(31)}03${"00".repeat(31)}04`)
const payer = privateKeyToAccount(
  "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
)

/** A recovery's chain over `createRootChain`'s answers, recording each request. */
const chainOf = (deployed: boolean) => {
  const held = createRootChain({
    account,
    state: { deployed, owners: [publicKey] }
  })
  const chain = connectSliceWalletRecoveryChain({
    account,
    chainId: base.id,
    connect: () => ({
      batchFetch: async () => [],
      chain: base,
      transport: custom(held.client)
    }),
    factoryVersion: sliceWalletCurrentDeploymentProfileId,
    payer
  })
  return { chain, held }
}

test("recovery requires the full transaction gas limit once per send, down to the last wei", async () => {
  const { chain } = chainOf(true)
  spyOn(chain.publicClient, "estimateFeesPerGas").mockResolvedValue({
    maxFeePerGas: 1_000_000_298n,
    maxPriorityFeePerGas: 1_000_000_000n
  })
  const required = 5_000_001_490_000_000n
  const balance = spyOn(chain.publicClient, "getBalance").mockResolvedValue(
    required
  )
  expect((await chain.getFunding()).requiredEoaBalance).toBe(required)
  expect((await chain.assertFunded()).requiredEoaBalance).toBe(required)
  await expect(chain.assertFunded(2)).rejects.toThrow(
    `Fund ${payer.address} with at least 0.00500000149 ETH on Base.`
  )
  balance.mockResolvedValue(2n * required - 1n)
  await expect(chain.assertFunded(2)).rejects.toThrow(
    `Fund ${payer.address} with at least 0.000000000000000001 ETH on Base.`
  )
  balance.mockResolvedValue(2n * required)
  expect((await chain.assertFunded(2)).requiredEoaBalance).toBe(required)
})

describe("a recovery's read of a chain's root", () => {
  test("is one request, deployed or not", async () => {
    const owner = getSliceWalletOwnerId(publicKey)
    const deployed = chainOf(true)
    expect(await deployed.chain.readRoot([owner])).toMatchObject({
      owners: [owner]
    })
    expect(deployed.held.requests).toEqual(["eth_call"])
    const fresh = chainOf(false)
    expect(await fresh.chain.readRoot([owner])).toBeNull()
    expect(fresh.held.requests).toEqual(["eth_call"])
  })
})

describe("the profile a recovery without the account's creation runs under", () => {
  type Held = "none" | "released" | "foreign" | "down"
  /** Each chain's answer to the account's `root()`, recording each request. */
  const chainsOf = (held: Readonly<Record<number, Held>>) => {
    const requests: [number, string][] = []
    const answer = (target: Address, callData: Hex, state: Held): Hex => {
      if (
        !isAddressEqual(target, account) ||
        decodeFunctionData({ abi: kernelRootAbi, data: callData })
          .functionName !== "root"
      )
        throw new Error("Unexpected call.")
      // An address without code returns nothing, successfully.
      if (state === "none") return "0x"
      return encodeFunctionResult({
        abi: kernelRootAbi,
        functionName: "root",
        result:
          state === "foreign"
            ? `0x01${"ab".repeat(20)}`
            : concat(["0x01", sliceWalletRootValidators[0] as Address])
      })
    }
    const connect = (chainId: number) => ({
      batchFetch: async () => [],
      chain: chainId === mainnet.id ? mainnet : base,
      transport: custom(
        {
          async request({ method, params }) {
            requests.push([chainId, method])
            const state = held[chainId] ?? "down"
            if (state === "down") throw new Error("The RPC is down.")
            if (method !== "eth_call")
              throw new Error(`Unexpected RPC request: ${method}`)
            const [{ data }] = params as [{ data: Hex }]
            const { args } = decodeFunctionData({ abi: multicall3Abi, data })
            return encodeFunctionResult({
              abi: multicall3Abi,
              functionName: "aggregate3",
              result: (
                args[0] as readonly { callData: Hex; target: Address }[]
              ).map(({ callData, target }) => ({
                returnData: answer(target, callData, state),
                success: true
              }))
            })
          }
        },
        { retryCount: 0 }
      )
    })
    return { connect, requests }
  }
  const read = (held: Readonly<Record<number, Held>>) => {
    const chains = chainsOf(held)
    const roots = readSliceWalletRecoveryRoots({
      account,
      chainIds: [mainnet.id, base.id],
      connect: chains.connect
    })
    return {
      profile: roots.then(pickSliceWalletRecoveryRootProfile),
      requests: chains.requests,
      roots
    }
  }

  test("is the released profile of the root a chain names, in one call on each chain", async () => {
    const found = read({ [mainnet.id]: "none", [base.id]: "released" })
    expect(await found.roots).toEqual([
      { deployed: false, profile: null },
      { deployed: true, profile: sliceWalletKernelV4Ep09R1DeploymentProfileId }
    ])
    expect(await found.profile).toBe(
      sliceWalletKernelV4Ep09R1DeploymentProfileId
    )
    expect(found.requests.toSorted(([left], [right]) => left - right)).toEqual([
      [mainnet.id, "eth_call"],
      [base.id, "eth_call"]
    ])
    // A chain that doesn't answer is passed over where another shows it.
    expect(
      await read({ [mainnet.id]: "down", [base.id]: "released" }).profile
    ).toBe(sliceWalletKernelV4Ep09R1DeploymentProfileId)
  })

  test("is none where every chain answers and none holds a released root", async () => {
    const found = read({ [mainnet.id]: "none", [base.id]: "foreign" })
    expect(await found.roots).toEqual([
      { deployed: false, profile: null },
      { deployed: true, profile: null }
    ])
    expect(await found.profile).toBeNull()
  })

  test("waits for a chain that didn't answer where no other shows the account", async () => {
    const found = read({ [mainnet.id]: "down", [base.id]: "none" })
    expect(await found.roots).toEqual([
      null,
      { deployed: false, profile: null }
    ])
    await expect(found.profile).rejects.toThrow(
      "The network could not be reached to read the account."
    )
  })
})
