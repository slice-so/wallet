import { describe, expect, it } from "bun:test"
import {
  createPublicClient,
  custom,
  encodeAbiParameters,
  encodeEventTopics,
  encodeFunctionResult,
  type Hex,
  http,
  numberToHex,
  RpcRequestError,
  type RpcUserOperation,
  zeroAddress,
  zeroHash
} from "viem"
import {
  entryPoint09Abi,
  entryPoint09Address,
  formatUserOperation,
  getUserOperationHash,
  type SmartAccount,
  toSmartAccount
} from "viem/account-abstraction"
import { base } from "viem/chains"
import { createSliceWalletAccountBundler } from "./accountBundler"
import { sendAgainOnUsedNonce } from "./usedNonceResend"

// The fixture's clock makes a block every 2 seconds; its chain states as much.
const blockTimeChain = { ...base, blockTime: 2_000 }
const usedNonce = "AA25 invalid account nonce"
const acceptedHash = `0x${"11".repeat(32)}` as Hex
const gas = {
  callGasLimit: 1n,
  maxFeePerGas: 2n,
  maxPriorityFeePerGas: 1n,
  preVerificationGas: 1n,
  verificationGasLimit: 1n
}

const hashOf = (operation: RpcUserOperation<"0.9">) =>
  getUserOperationHash({
    chainId: base.id,
    entryPointAddress: entryPoint09Address,
    entryPointVersion: "0.9",
    userOperation: formatUserOperation(operation)
  })

/**
 * A Base-like chain on a clock (by default a block every 2 seconds) where the account's
 * nonce 0 is used at `usedAt`, and a bundler in front of it. A signature is
 * the account's: a passkey prompt for a root account, none for a permission
 * account's key, which is why a second one must never follow an operation
 * that ran.
 *
 * - `otherRunsBeforeRefusal`: another operation of the account runs at the
 *   nonce while the first signature is pending, that many seconds before the
 *   bundler refuses the first.
 * - `lostAnswer`: the first operation runs, its bundler's answer is lost, and
 *   the fallback refuses it at its now used nonce. Its receipt shows
 *   `receiptDelay` seconds after it ran.
 */
const setup = async ({
  blockTime = blockTimeChain.blockTime,
  lostAnswer = false,
  otherRunsBeforeRefusal,
  readableChain = true,
  receiptDelay = 20n,
  refusal = { code: -32500, message: usedNonce }
}: {
  blockTime?: number
  lostAnswer?: boolean
  otherRunsBeforeRefusal?: bigint
  readableChain?: boolean
  receiptDelay?: bigint
  refusal?: { code: number; message: string }
} = {}) => {
  const blockAt = (time: bigint) => (time * 1000n) / BigInt(blockTime)
  const timeAt = (block: bigint) => (block * BigInt(blockTime)) / 1000n
  let now = 10_000n
  let usedAt: bigint | null = null
  let ran: { hash: Hex; at: bigint } | null = null
  const nonceAt = (time: bigint) =>
    usedAt !== null && time >= usedAt ? 1n : 0n
  const sent: RpcUserOperation<"0.9">[] = []
  const waits: number[] = []
  let signatures = 0

  const fetchFn: typeof fetch = Object.assign(
    async (input: Parameters<typeof fetch>[0], init?: RequestInit) => {
      const body = (await new Request(input, init).json()) as {
        id: number
        method: string
        params: [RpcUserOperation<"0.9">]
      }
      if (body.method !== "eth_sendUserOperation")
        throw new Error(`Unexpected bundler RPC: ${body.method}`)
      const [operation] = body.params
      sent.push(operation)
      const refuse = () =>
        Response.json({ error: refusal, id: body.id, jsonrpc: "2.0" })
      if (lostAnswer && sent.length === 1) {
        usedAt = now
        ran = { at: now, hash: hashOf(operation) }
        return refuse()
      }
      if (BigInt(operation.nonce) < nonceAt(now)) return refuse()
      return Response.json({
        id: body.id,
        jsonrpc: "2.0",
        result: acceptedHash
      })
    },
    { preconnect: () => {} }
  )
  const client = createPublicClient({
    chain: { ...blockTimeChain, blockTime },
    transport: custom(
      {
        request: async ({
          method,
          params
        }: {
          method: string
          params: readonly unknown[]
        }) => {
          if (method === "eth_getCode") return "0x01"
          if (!readableChain) throw new Error("The chain is unavailable.")
          if (method === "eth_getBlockByNumber") {
            const tag = params[0] as Hex | "latest"
            const number = tag === "latest" ? blockAt(now) : BigInt(tag)
            return {
              hash: zeroHash,
              number: numberToHex(number),
              timestamp: numberToHex(timeAt(number)),
              transactions: []
            }
          }
          if (method === "eth_getLogs") {
            const { fromBlock, toBlock } = params[0] as {
              fromBlock: Hex
              toBlock: Hex
            }
            if (
              usedAt === null ||
              blockAt(usedAt) < BigInt(fromBlock) ||
              blockAt(usedAt) > BigInt(toBlock)
            )
              return []
            return [
              {
                address: entryPoint09Address,
                topics: encodeEventTopics({
                  abi: entryPoint09Abi,
                  eventName: "UserOperationEvent",
                  args: {
                    sender: zeroAddress,
                    userOpHash: ran?.hash ?? acceptedHash,
                    paymaster: zeroAddress
                  }
                }),
                data: encodeAbiParameters(
                  [
                    { type: "uint256" },
                    { type: "bool" },
                    { type: "uint256" },
                    { type: "uint256" }
                  ],
                  [0n, true, 1n, 1n]
                )
              }
            ]
          }
          if (method === "eth_call")
            return encodeFunctionResult({
              abi: entryPoint09Abi,
              functionName: "getNonce",
              result: nonceAt(timeAt(BigInt(params[1] as Hex)))
            })
          throw new Error(`Unexpected node RPC: ${method}`)
        }
      },
      { retryCount: 0 }
    )
  })
  const account = await toSmartAccount({
    client,
    encodeCalls: async () => "0x",
    entryPoint: {
      abi: entryPoint09Abi,
      address: entryPoint09Address,
      version: "0.9"
    },
    getAddress: async () => zeroAddress,
    getFactoryArgs: async () => ({}),
    getNonce: async () => nonceAt(now),
    getStubSignature: async () => "0x",
    signMessage: async () => "0x",
    signTypedData: async () => "0x",
    signUserOperation: async () => {
      signatures += 1
      if (signatures === 1 && otherRunsBeforeRefusal !== undefined) {
        // The prompt stays open long enough for the other operation to run.
        now += otherRunsBeforeRefusal > 60n ? otherRunsBeforeRefusal + 1n : 60n
        usedAt = now - otherRunsBeforeRefusal
      }
      return "0x1234"
    }
  })
  const send = () =>
    sendAgainOnUsedNonce({
      account,
      chainId: base.id,
      client,
      readReceipt: async (hash) =>
        ran !== null && ran.hash === hash && now >= ran.at + receiptDelay
          ? { success: true }
          : null,
      send: (signer: SmartAccount) =>
        createSliceWalletAccountBundler({
          account: signer,
          bundlerUrl: "https://id-registry.slice.so/v1/wallet-rpc/8453/bundler",
          chain: blockTimeChain,
          client,
          transportForUrl: (url) => http(url, { fetchFn })
        }).sendUserOperation({
          calls: [{ to: zeroAddress, value: 0n }],
          ...gas
        }),
      wait: async (ms) => {
        waits.push(ms)
        now += BigInt(ms / 1_000)
      }
    })
  return { account, client, send, sent, signatures: () => signatures, waits }
}

describe("sending again on a used nonce", () => {
  it("answers with whichever operation ran at the nonce, the one signed before it too", async () => {
    const signed: Hex[] = []
    const { account, client } = await setup()
    const operation = (maxFeePerGas: bigint) => ({
      ...gas,
      callData: "0x" as Hex,
      maxFeePerGas,
      nonce: 0n,
      sender: zeroAddress,
      signature: "0x" as Hex
    })
    const hash = await sendAgainOnUsedNonce({
      account,
      chainId: base.id,
      client,
      // The first ran through a bundler whose answer was lost.
      readReceipt: async (candidate) =>
        candidate === signed[0] ? { success: true } : null,
      send: async (signer) => {
        for (const maxFeePerGas of [2n, 3n]) {
          const unsigned = operation(maxFeePerGas)
          const signature = await signer.signUserOperation(unsigned)
          signed.push(
            getUserOperationHash({
              chainId: base.id,
              entryPointAddress: entryPoint09Address,
              entryPointVersion: "0.9",
              userOperation: { ...unsigned, signature }
            })
          )
        }
        throw new RpcRequestError({
          body: {},
          error: { code: -32500, message: usedNonce },
          url: "https://bundler.example"
        })
      },
      wait: async () => undefined
    })
    expect(signed).toHaveLength(2)
    expect(hash).toBe(signed[0] as Hex)
  })

  it("keeps an operation that ran though its answer was lost, never signing another", async () => {
    // The bundler took and ran the operation, its answer was lost, and the
    // fallback refused it at the nonce it had used. Its receipt shows late.
    const { send, sent, signatures, waits } = await setup({ lostAnswer: true })

    const hash = await send()

    expect(hash).toBe(hashOf(sent[0] as RpcUserOperation<"0.9">))
    expect(signatures()).toBe(1)
    expect(sent).toHaveLength(1)
    // Its nonce was used in the last blocks: the receipt window was waited
    // out once before the receipt showed.
    expect(waits).toEqual([30_000])
  })

  it("keeps the original hash when its receipt lags a settled nonce", async () => {
    const { send, sent, signatures } = await setup({
      lostAnswer: true,
      receiptDelay: 90n
    })
    const hash = await send()
    expect(hash).toBe(hashOf(sent[0] as RpcUserOperation<"0.9">))
    expect(signatures()).toBe(1)
    expect(sent).toHaveLength(1)
  })

  it("answers with the refused operation while nothing settles it", async () => {
    const { send, sent, signatures, waits } = await setup({
      lostAnswer: true,
      readableChain: false,
      receiptDelay: 10_000n
    })

    const hash = await send()

    // Its status tells whether it ran: no other operation is signed for it.
    expect(hash).toBe(hashOf(sent[0] as RpcUserOperation<"0.9">))
    expect(signatures()).toBe(1)
    expect(sent).toHaveLength(1)
    expect(waits).toEqual([30_000])
  })

  it("signs again on the next nonce once a settled block shows another operation used it", async () => {
    const { send, sent, signatures, waits } = await setup({
      otherRunsBeforeRefusal: 45n
    })

    const hash = await send()

    expect(hash).toBe(acceptedHash)
    expect(signatures()).toBe(2)
    expect(sent.map((operation) => BigInt(operation.nonce))).toEqual([0n, 1n])
    expect(waits).toEqual([])
  })

  it("finds another operation two minutes earlier on a 200 ms chain", async () => {
    const { send, sent } = await setup({
      blockTime: 200,
      otherRunsBeforeRefusal: 120n
    })
    expect(await send()).toBe(acceptedHash)
    expect(sent.map((operation) => BigInt(operation.nonce))).toEqual([0n, 1n])
  })

  it("waits out the receipt window for a nonce another operation used moments before", async () => {
    const { send, sent, signatures, waits } = await setup({
      otherRunsBeforeRefusal: 5n
    })

    expect(await send()).toBe(acceptedHash)
    expect(waits).toEqual([30_000])
    expect(signatures()).toBe(2)
    expect(sent.map((operation) => BigInt(operation.nonce))).toEqual([0n, 1n])
  })

  it("never signs again for an operation still in the mempool at the nonce", async () => {
    const { send, sent, signatures } = await setup({
      otherRunsBeforeRefusal: 45n,
      refusal: {
        code: -32602,
        message: `${usedNonce}: User operation already present in mempool, bump the gas price by minimum 10%`
      }
    })

    await expect(send()).rejects.toThrow()
    expect(signatures()).toBe(1)
    expect(sent).toHaveLength(1)
  })
})
