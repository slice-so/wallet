import { describe, expect, it, mock } from "bun:test"
import { createPublicClient, custom, type Hex, http, zeroAddress } from "viem"
import {
  entryPoint09Abi,
  entryPoint09Address,
  formatUserOperationRequest,
  toSmartAccount
} from "viem/account-abstraction"
import { base } from "viem/chains"
import { createSliceWalletAccountBundler } from "./accountBundler"
import { canonicalizeSliceWalletPaymasterContext } from "./paymasterContext"

describe("account bundler paymaster context", () => {
  it("keeps canonical context byte-identical through stub, final, and repricing", async () => {
    const methods: string[] = []
    const serializedContexts: string[] = []
    const paymaster = "0x0000000000000000000000000000000000000001"
    const paymasterTransport = custom({
      request: async ({ method, params }) => {
        methods.push(method)
        serializedContexts.push(JSON.stringify(params?.[3]))
        return method === "pm_getPaymasterStubData"
          ? {
              isFinal: false,
              paymaster,
              paymasterData: "0x1234",
              paymasterPostOpGasLimit: "0x1",
              paymasterVerificationGasLimit: "0x1"
            }
          : {
              paymaster,
              paymasterData: "0x5678",
              paymasterPostOpGasLimit: "0x1",
              paymasterVerificationGasLimit: "0x1"
            }
      }
    })
    const publicClient = createPublicClient({
      chain: base,
      transport: custom({
        request: async ({ method }) => {
          if (method === "eth_getCode") return "0x01"
          throw new Error(`Unexpected node RPC: ${method}`)
        }
      })
    })
    const account = await toSmartAccount({
      client: publicClient,
      encodeCalls: async () => "0x",
      entryPoint: {
        abi: entryPoint09Abi,
        address: entryPoint09Address,
        version: "0.9"
      },
      getAddress: async () => zeroAddress,
      getFactoryArgs: async () => ({}),
      getNonce: async () => 0n,
      getStubSignature: async () => "0x",
      signMessage: async () => "0x",
      signTypedData: async () => "0x",
      signUserOperation: async () => "0x"
    })
    const context = canonicalizeSliceWalletPaymasterContext({
      policy: { id: "checkout", version: 1 },
      tags: ["buyer", "portable"]
    })
    const bundler = createSliceWalletAccountBundler({
      account,
      bundlerUrl: "https://bundler.example",
      chain: base,
      client: publicClient,
      paymasterService: { context, url: "https://paymaster.example" },
      transportForUrl: (url) =>
        url === "https://paymaster.example"
          ? paymasterTransport
          : custom({
              request: async () => {
                throw new Error("Preparing the operation must not submit it.")
              }
            })
    })
    const prepare = (maxFeePerGas: bigint) =>
      bundler.prepareUserOperation({
        callData: "0x" as Hex,
        callGasLimit: 1n,
        maxFeePerGas,
        maxPriorityFeePerGas: 1n,
        nonce: 0n,
        preVerificationGas: 1n,
        signature: "0x",
        verificationGasLimit: 1n
      })

    await prepare(2n)
    await prepare(3n)

    expect(methods).toEqual([
      "pm_getPaymasterStubData",
      "pm_getPaymasterData",
      "pm_getPaymasterStubData",
      "pm_getPaymasterData"
    ])
    expect(new Set(serializedContexts)).toEqual(
      new Set([context.canonicalJson])
    )
    expect(Object.isFrozen(context.value)).toBe(true)
  })
})

describe("account bundler sponsorship", () => {
  const sliceIdPaymaster =
    "https://id-registry.slice.so/v1/wallet-rpc/8453/paymaster"
  const appPaymaster = "https://shop.example/api/paymaster"
  const operationHash = `0x${"11".repeat(32)}` as Hex
  const setup = async ({
    bundlerError,
    refuseAt,
    paused = false,
    sliceIdPaymaster: paymasterUrl = sliceIdPaymaster
  }: {
    refuseAt?: "estimate" | "send" | "lost"
    bundlerError?: { code: number; message: string }
    paused?: boolean
    sliceIdPaymaster?: string
  } = {}) => {
    const sent: Record<string, unknown>[] = []
    const paymasterCalls: string[] = []
    const fetchFn: typeof fetch = Object.assign(
      async (input: Parameters<typeof fetch>[0], init?: RequestInit) => {
        const request = new Request(input, init)
        const body = (await request.json()) as {
          id: number
          method: string
          params: Record<string, unknown>[]
        }
        if (
          request.url === paymasterUrl ||
          request.url === appPaymaster ||
          request.url === `${appPaymaster}?estimate`
        ) {
          paymasterCalls.push(request.url)
          if (refuseAt)
            return Response.json({
              id: body.id,
              jsonrpc: "2.0",
              result: {
                paymaster: "0x0000000000000000000000000000000000000001",
                paymasterData: "0x1234",
                paymasterVerificationGasLimit: "0x1",
                paymasterPostOpGasLimit: "0x1"
              }
            })
          return Response.json(
            {
              error: {
                code: -32000,
                message: paused
                  ? "Slice ID sponsors no operation on this chain for now"
                  : "No Slice ID paymaster sponsors this operation",
                ...(paused ? { data: { retryAfter: 600 } } : {})
              },
              id: body.id,
              jsonrpc: "2.0"
            },
            paused
              ? { headers: { "retry-after": "600" }, status: 503 }
              : { status: 403 }
          )
        }
        if (body.method === "eth_estimateUserOperationGas")
          return Response.json({
            id: body.id,
            jsonrpc: "2.0",
            ...(body.params[0]?.paymaster
              ? {
                  error: {
                    code: -32500,
                    message:
                      "UserOperation reverted during simulation with reason: AA31 paymaster deposit too low"
                  }
                }
              : bundlerError
                ? { error: bundlerError }
                : {
                    result: {
                      callGasLimit: "0x1",
                      preVerificationGas: "0x1",
                      verificationGasLimit: "0x1"
                    }
                  })
          })
        if (body.method !== "eth_sendUserOperation")
          throw new Error(`Unexpected bundler RPC: ${body.method}`)
        sent.push(body.params[0] ?? {})
        if (body.params[0]?.paymaster && refuseAt)
          return Response.json({
            id: body.id,
            jsonrpc: "2.0",
            error: {
              code: refuseAt === "lost" ? -32603 : -32508,
              message: "AA31 paymaster deposit too low"
            }
          })
        return Response.json({
          id: body.id,
          jsonrpc: "2.0",
          ...(bundlerError
            ? { error: bundlerError }
            : { result: operationHash })
        })
      },
      { preconnect: () => {} }
    )
    const publicClient = createPublicClient({
      chain: base,
      transport: custom({
        request: async ({ method }) => {
          if (method === "eth_getCode") return "0x01"
          throw new Error(`Unexpected node RPC: ${method}`)
        }
      })
    })
    const sign = mock(async () => "0x1234" as Hex)
    const account = await toSmartAccount({
      client: publicClient,
      encodeCalls: async () => "0x",
      entryPoint: {
        abi: entryPoint09Abi,
        address: entryPoint09Address,
        version: "0.9"
      },
      getAddress: async () => zeroAddress,
      getFactoryArgs: async () => ({}),
      getNonce: async () => 0n,
      getStubSignature: async () => "0x",
      signMessage: async () => "0x",
      signTypedData: async () => "0x",
      signUserOperation: sign
    })
    const bundlerFor = (
      paymasterService?: Parameters<
        typeof createSliceWalletAccountBundler
      >[0]["paymasterService"],
      accountPaysFees?: boolean,
      signsAgain?: boolean
    ) =>
      createSliceWalletAccountBundler({
        account,
        ...(accountPaysFees === undefined ? {} : { accountPaysFees }),
        ...(signsAgain === undefined ? {} : { signsAgain }),
        bundlerUrl: "https://id-registry.slice.so/v1/wallet-rpc/8453/bundler",
        chain: base,
        client: publicClient,
        defaultPaymasterUrl: paymasterUrl,
        ...(paymasterService === undefined ? {} : { paymasterService }),
        transportForUrl: (url) => http(url, { fetchFn })
      })
    return { bundlerFor, paymasterCalls, sent, sign }
  }
  const gas = {
    callGasLimit: 1n,
    maxFeePerGas: 2n,
    maxPriorityFeePerGas: 1n,
    preVerificationGas: 1n,
    verificationGasLimit: 1n
  }

  const calls = [{ to: zeroAddress, value: 0n }]
  it("estimates again at the pinned nonce before one signature", async () => {
    const { bundlerFor, sent, sign } = await setup({
      refuseAt: "estimate",
      sliceIdPaymaster: `${sliceIdPaymaster}?estimate`
    })
    await bundlerFor().sendUserOperation({
      calls,
      nonce: 17n,
      maxFeePerGas: 2n,
      maxPriorityFeePerGas: 1n
    })
    expect(sign).toHaveBeenCalledTimes(1)
    expect(sent).toHaveLength(1)
    expect(sent[0]?.nonce).toBe("0x11")
    expect(sent[0]?.paymaster).toBeUndefined()
  })
  it("reports the account's shortfall after a refused sponsored estimate", async () => {
    const { bundlerFor, sign } = await setup({
      refuseAt: "estimate",
      sliceIdPaymaster: `${sliceIdPaymaster}?empty`,
      bundlerError: { code: -32500, message: "AA21 didn't pay prefund" }
    })
    await expect(
      bundlerFor().sendUserOperation({
        calls,
        maxFeePerGas: 2n,
        maxPriorityFeePerGas: 1n
      })
    ).rejects.toThrow("needs more ETH on Base")
    expect(sign).not.toHaveBeenCalled()
  })
  for (const refuseAt of ["send", "lost"] as const)
    it(
      "signs once and skips sponsorship only after a definite refusal: " +
        refuseAt,
      async () => {
        const { bundlerFor, sent, sign } = await setup({
          refuseAt,
          sliceIdPaymaster: `${sliceIdPaymaster}?${refuseAt}`
        })
        await expect(
          bundlerFor().sendUserOperation({ calls, ...gas })
        ).rejects.toThrow()
        expect(sent).toHaveLength(1)
        expect(sign).toHaveBeenCalledTimes(1)
        const next = await bundlerFor().prepareUserOperation({ calls, ...gas })
        expect(next.paymaster !== undefined).toBe(refuseAt === "lost")
      }
    )
  it("signs once more at the refused nonce, for the account to pay, where the send asks for it", async () => {
    const { bundlerFor, sent, sign } = await setup({
      refuseAt: "send",
      sliceIdPaymaster: `${sliceIdPaymaster}?again`
    })
    expect(
      await bundlerFor(undefined, undefined, true).sendUserOperation({
        calls,
        ...gas
      })
    ).toBe(operationHash)
    expect(sign).toHaveBeenCalledTimes(2)
    expect(sent.map(({ nonce, paymaster }) => [nonce, paymaster])).toEqual([
      ["0x0", "0x0000000000000000000000000000000000000001"],
      ["0x0", undefined]
    ])
  })
  it("never signs again when a bundler's answer leaves the operation's fate open", async () => {
    const { bundlerFor, sent, sign } = await setup({
      refuseAt: "lost",
      sliceIdPaymaster: `${sliceIdPaymaster}?again-lost`
    })
    await expect(
      bundlerFor(undefined, undefined, true).sendUserOperation({
        calls,
        ...gas
      })
    ).rejects.toThrow()
    expect(sign).toHaveBeenCalledTimes(1)
    expect(sent).toHaveLength(1)
  })
  it("remembers a refusal through the separate signed RPC without resubmitting", async () => {
    const { bundlerFor, sent } = await setup({
      refuseAt: "send",
      sliceIdPaymaster: `${sliceIdPaymaster}?raw`
    })
    const bundler = bundlerFor()
    const prepared = await bundler.prepareUserOperation({ calls, ...gas })
    const signature = await bundler.account.signUserOperation(prepared)
    await expect(
      bundler.request({
        method: "eth_sendUserOperation",
        params: [
          formatUserOperationRequest({ ...prepared, signature }),
          entryPoint09Address
        ]
      })
    ).rejects.toThrow("Slice ID doesn't cover this network fee now.")
    expect(sent).toHaveLength(1)
    expect(
      (await bundlerFor().prepareUserOperation({ calls, ...gas })).paymaster
    ).toBeUndefined()
  })

  it("keeps the app's paymaster on an estimate refusal unless the grant pays", async () => {
    const { bundlerFor, sign } = await setup({ refuseAt: "estimate" })
    const input = { calls, maxFeePerGas: 2n, maxPriorityFeePerGas: 1n }
    await expect(
      bundlerFor({ url: `${appPaymaster}?estimate` }).prepareUserOperation(
        input
      )
    ).rejects.toThrow()
    expect(
      (
        await bundlerFor(
          { url: `${appPaymaster}?estimate` },
          true
        ).prepareUserOperation(input)
      ).paymaster
    ).toBeUndefined()
    expect(sign).not.toHaveBeenCalled()
  })

  it("sends unsponsored where Slice ID's paymaster sponsors nothing", async () => {
    const { bundlerFor, paymasterCalls, sent } = await setup()

    expect(
      await bundlerFor().sendUserOperation({
        calls: [{ to: zeroAddress, value: 0n }],
        ...gas
      })
    ).toBe(operationHash)
    expect(paymasterCalls).toEqual([sliceIdPaymaster])
    expect(sent).toHaveLength(1)
    expect(sent[0]?.paymaster).toBeUndefined()
    expect(sent[0]?.signature).toBe("0x1234")

    const prepared = await bundlerFor({}).prepareUserOperation({
      calls: [{ to: zeroAddress, value: 0n }],
      ...gas
    })
    expect(prepared.paymaster).toBeUndefined()
    expect(paymasterCalls).toEqual([sliceIdPaymaster, sliceIdPaymaster])
  })

  it("names the currency and chain when the account can't pay an unsponsored fee", async () => {
    const { bundlerFor, sent } = await setup({
      bundlerError: {
        code: -32000,
        message:
          "precheck failed: sender balance and deposit together is 1 but must be at least 120 to pay for this operation"
      }
    })
    await expect(
      bundlerFor().sendUserOperation({
        calls: [{ to: zeroAddress, value: 0n }],
        ...gas
      })
    ).rejects.toThrow(
      "Your Slice ID account needs more ETH on Base to cover the network fee."
    )
    expect(sent).toHaveLength(1)
    expect(sent[0]?.paymaster).toBeUndefined()
  })

  it("stops asking while Slice ID's paymaster says it sponsors nothing on the chain for now", async () => {
    // A paymaster of this test alone: the pause outlives it.
    const pausedPaymaster = `${sliceIdPaymaster}?paused`
    const { bundlerFor, paymasterCalls, sent } = await setup({
      paused: true,
      sliceIdPaymaster: pausedPaymaster
    })

    for (const _ of [1, 2])
      expect(
        await bundlerFor().sendUserOperation({
          calls: [{ to: zeroAddress, value: 0n }],
          ...gas
        })
      ).toBe(operationHash)
    // Asked once: the second operation goes unsponsored without asking.
    expect(paymasterCalls).toEqual([pausedPaymaster])
    expect(sent).toHaveLength(2)
    expect(sent.every((operation) => operation.paymaster === undefined)).toBe(
      true
    )
  })

  it("drops a failing paymaster the app names only where the account pays what it doesn't", async () => {
    const { bundlerFor, paymasterCalls, sent } = await setup()

    expect(
      await bundlerFor({ url: appPaymaster }, true).sendUserOperation({
        calls: [{ to: zeroAddress, value: 0n }],
        ...gas
      })
    ).toBe(operationHash)
    // The app's paymaster, then the account: Slice ID's isn't asked.
    expect(paymasterCalls).toEqual([appPaymaster])
    expect(sent).toHaveLength(1)
    expect(sent[0]?.paymaster).toBeUndefined()
  })

  it("never drops a paymaster the app names", async () => {
    const { bundlerFor, paymasterCalls, sent } = await setup()

    await expect(
      bundlerFor({ url: appPaymaster }).sendUserOperation({
        calls: [{ to: zeroAddress, value: 0n }],
        ...gas
      })
    ).rejects.toThrow()
    expect(paymasterCalls).toEqual([appPaymaster])
    expect(sent).toEqual([])
  })
})
