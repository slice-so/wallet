import { describe, expect, it } from "bun:test"
import { cosignedSessionSignerAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  createPublicClient,
  custom,
  decodeFunctionData,
  encodeFunctionResult,
  getAbiItem,
  type Hex,
  numberToHex,
  pad,
  zeroAddress
} from "viem"
import { base } from "viem/chains"
import { sliceWalletKernelAddresses } from "./constants"
import {
  createSliceCheckoutPolicyDescriptor,
  createSliceStoreManagementPolicyDescriptor
} from "./execution/commerce/policies"
import { kernelAccountAbi } from "./kernel/abi"
import { getSliceWalletSignerId } from "./ownerKey"
import {
  buildSliceWalletPermissionInstallCalls,
  encodeSliceWalletCheckoutPermissionInstallCall,
  encodeSliceWalletPermissionInstallCall,
  getSliceWalletExecutionKeyState,
  getSliceWalletExecutionKeyStates,
  getSliceWalletSessionCoSigner,
  isSliceWalletCheckoutPermissionInstalled,
  isSliceWalletCosignedPermissionInstalled,
  isSliceWalletPermissionInstallCall
} from "./permission"
import { createNativeTransferCallRule, getWalletPermissionId } from "./policy"
import { encodeSliceWalletSessionSigner } from "./sessionKey"
import { recordMulticalls } from "./test/recordMulticalls"
import type { SliceWalletFrameSession } from "./types/frame"
import type { SliceKernelClient } from "./types/kernel"
import type { WalletPolicyDescriptor } from "./types/policy"

const account = "0x2222222222222222222222222222222222222222" as const
const store = "0x3333333333333333333333333333333333333333" as const
const coSigner = "0x4444444444444444444444444444444444444444" as const

const toSession = (
  policy: WalletPolicyDescriptor,
  key: Hex,
  checkout?: SliceWalletFrameSession["checkout"]
): SliceWalletFrameSession => {
  // A co-signed key's signer: the leanSPHINCS verifier, then `key`.
  const publicKey = encodeSliceWalletSessionSigner(key)
  const signerId = getSliceWalletSignerId(publicKey)
  return {
    account,
    chainId: base.id,
    ...(checkout === undefined ? {} : { checkout }),
    coSignerAddress: coSigner,
    expiresAt: policy.validUntil,
    grantKind: checkout === undefined ? "management" : "checkout",
    permissionId: getWalletPermissionId(policy, signerId),
    policy,
    publicKey,
    signerId
  }
}

const management = toSession(
  createSliceStoreManagementPolicyDescriptor({
    account,
    chainId: base.id,
    expiresAt: 2_000_000_000,
    startsAt: 1_999_996_400,
    operations: ["editProductMetadata"],
    stores: [{ address: store, slicerId: 7n }]
  }),
  `0x${"55".repeat(40)}`
)
const checkoutPolicy = createSliceCheckoutPolicyDescriptor({
  account,
  chainId: base.id,
  expiresAt: 2_000_000_000,
  startsAt: 1_999_996_400
})
const checkout = toSession(checkoutPolicy, `0x${"66".repeat(40)}`, {
  allowanceUsdMicros: "100000000"
})
const limitedCheckout = toSession(checkoutPolicy, `0x${"66".repeat(40)}`, {
  limits: { currency: "USD", monthly: 100 },
  termsVersion: 1,
  termsSalt: `0x${"ab".repeat(32)}` as const
})

const undeployedClient = createPublicClient({
  chain: base,
  transport: custom({
    async request({ method }) {
      if (method === "eth_getCode") return "0x"
      throw new Error(`Unexpected RPC request: ${method}`)
    }
  })
})

describe("canonical permission install call", () => {
  it.each([
    ["management", management],
    ["checkout", checkout],
    ["checkout with limits", limitedCheckout]
  ])(
    "matches the %s install that onboarding builds",
    async (_label, session) => {
      const { calls } = await buildSliceWalletPermissionInstallCalls({
        account,
        client: undeployedClient,
        session
      })
      expect(calls).toEqual([encodeSliceWalletPermissionInstallCall(session)])
      const [install] = calls
      if (install === undefined) throw new Error("Expected an install call.")
      expect(
        isSliceWalletPermissionInstallCall({ call: install, session })
      ).toBe(true)
    }
  )

  it("keeps the checkout encoder identical and checkout-only", () => {
    expect(encodeSliceWalletCheckoutPermissionInstallCall(checkout)).toEqual(
      encodeSliceWalletPermissionInstallCall(checkout)
    )
    expect(() =>
      encodeSliceWalletCheckoutPermissionInstallCall(management)
    ).toThrow("Expected a checkout permission.")
  })

  it("rejects another key, a changed limits commitment, value and target", () => {
    const install = encodeSliceWalletPermissionInstallCall(management)
    const otherKey = toSession(management.policy, `0x${"77".repeat(40)}`)
    expect(
      isSliceWalletPermissionInstallCall({ call: install, session: otherKey })
    ).toBe(false)
    // The terms hash is outside the four-byte permission ID, so only the full calldata binds it.
    expect(limitedCheckout.permissionId).toBe(checkout.permissionId)
    expect(
      isSliceWalletPermissionInstallCall({
        call: encodeSliceWalletPermissionInstallCall(checkout),
        session: limitedCheckout
      })
    ).toBe(false)
    expect(
      isSliceWalletPermissionInstallCall({
        call: encodeSliceWalletPermissionInstallCall(limitedCheckout),
        session: {
          ...limitedCheckout,
          checkout: {
            limits: { currency: "USD", monthly: 100 },
            termsVersion: 2,
            termsSalt: `0x${"ab".repeat(32)}` as const
          }
        }
      })
    ).toBe(false)
    expect(
      isSliceWalletPermissionInstallCall({
        call: { ...install, value: 1n },
        session: management
      })
    ).toBe(false)
    expect(
      isSliceWalletPermissionInstallCall({
        call: { ...install, to: store },
        session: management
      })
    ).toBe(false)
    expect(
      isSliceWalletPermissionInstallCall({
        call: { ...install, data: install.data.slice(0, -2) as Hex },
        session: management
      })
    ).toBe(false)
  })
})

describe("installed co-signed permission", () => {
  const {
    scopedCallPolicy,
    timestampPolicy,
    cosignedSessionSigner,
    slicerRegistryHook
  } = sliceWalletKernelAddresses
  const { permissionId, signerId } = management
  const installedAccount = (storedSigner = signerId) =>
    recordMulticalls((data) => {
      const read = decodeFunctionData({
        abi: [
          getAbiItem({ abi: kernelAccountAbi, name: "nonce" }),
          getAbiItem({ abi: kernelAccountAbi, name: "isModuleInstalled" }),
          getAbiItem({ abi: cosignedSessionSignerAbi, name: "configuration" })
        ],
        data
      })
      if (read.functionName === "configuration") {
        return encodeFunctionResult({
          abi: cosignedSessionSignerAbi,
          functionName: "configuration",
          result: [storedSigner, coSigner, true]
        })
      }
      // Nonce one and all modules installed.
      return numberToHex(1, { size: 32 })
    })

  it.each([
    ["signer", { signerId: management.signerId }],
    ["permission", { permissionId: management.permissionId }]
  ] as const)(
    "rejects an inconsistent checkout %s id before RPC",
    async (_, change) => {
      const { client, requests } = installedAccount(checkout.signerId)
      expect(
        await isSliceWalletCheckoutPermissionInstalled({
          client,
          session: { ...checkout, ...change }
        })
      ).toBe(false)
      expect(requests).toEqual([])
    }
  )

  it("keeps checkout verification together despite a small client batch size", async () => {
    const { client, requests } = installedAccount(checkout.signerId)
    expect(
      await isSliceWalletCheckoutPermissionInstalled({
        client,
        session: checkout
      })
    ).toBe(true)
    expect(requests).toEqual([
      { method: "eth_call", block: "latest", calls: 4 }
    ])
  })

  it("keeps one execution key together but chunks lists at the client limit", async () => {
    const { client, requests } = installedAccount()
    const state = { installNonce: 1n, status: "installed" } as const
    expect(
      await getSliceWalletExecutionKeyState({ client, session: management })
    ).toEqual(state)
    expect(requests).toEqual([
      { method: "eth_getCode", block: "latest" },
      { method: "eth_call", block: "latest", calls: 5 }
    ])
    requests.length = 0
    expect(
      await getSliceWalletExecutionKeyStates({
        client,
        keys: [{ session: management }, { session: checkout }]
      })
    ).toEqual([state, state])
    expect(requests).toEqual([
      { method: "eth_getCode", block: "latest" },
      ...Array.from({ length: 8 }, () => ({
        method: "eth_call",
        block: "latest",
        calls: 1
      }))
    ])
  })

  it("keeps all six management reads together despite a small client batch size", async () => {
    const { client, requests } = installedAccount()
    expect(
      await isSliceWalletCosignedPermissionInstalled({
        client,
        session: management
      })
    ).toBe(true)
    expect(requests).toEqual([
      { method: "eth_getCode", block: "latest" },
      { method: "eth_call", block: "latest", calls: 6 }
    ])
  })

  it.each([
    ["public key", { publicKey: checkout.publicKey }],
    ["signer id", { signerId: checkout.signerId }],
    ["permission id", { permissionId: "0x12345678" as const }]
  ] as const)(
    "rejects an inconsistent %s before reading the chain",
    async (_label, change) => {
      const { client, requests } = installedAccount()
      expect(
        await isSliceWalletCosignedPermissionInstalled({
          client,
          session: { ...management, ...change }
        })
      ).toBe(false)
      expect(requests).toEqual([])
    }
  )

  const verify = async ({
    deployed = true,
    hookInstalled = true,
    nonce = 1n,
    stored = [signerId, coSigner, true]
  }: {
    deployed?: boolean
    hookInstalled?: boolean
    nonce?: bigint | null
    stored?: readonly [Address, Address, boolean] | Error
  } = {}) => {
    const reads: string[] = []
    const configuration = () => {
      if (stored instanceof Error) throw stored
      return stored
    }
    const client = Object.assign(Object.create(null) as SliceKernelClient, {
      getCode: async ({ address }: { address: Address }) => {
        expect(address).toBe(account)
        reads.push("code")
        return deployed ? "0x6000" : "0x"
      },
      readContract: async () => {
        reads.push("configuration")
        return configuration()
      },
      multicall: async ({
        allowFailure,
        contracts
      }: {
        allowFailure: boolean
        contracts: readonly {
          address: Address
          functionName: string
          args: readonly (Hex | bigint)[]
        }[]
      }) => {
        reads.push("multicall")
        expect(allowFailure).toBe(false)
        expect(
          contracts.map(({ address, functionName, args }) => [
            address,
            functionName,
            ...args
          ])
        ).toEqual([
          [account, "nonce", 0n],
          [account, "isModuleInstalled", 5n, scopedCallPolicy, permissionId],
          [account, "isModuleInstalled", 5n, timestampPolicy, permissionId],
          [
            account,
            "isModuleInstalled",
            6n,
            cosignedSessionSigner,
            permissionId
          ],
          [
            account,
            "isModuleInstalled",
            11n,
            slicerRegistryHook,
            `0x0102${permissionId.slice(2)}${"00".repeat(16)}`
          ],
          [
            cosignedSessionSigner,
            "configuration",
            pad(permissionId, { dir: "right", size: 32 }),
            account
          ]
        ])
        return [nonce, true, true, true, hookInstalled, configuration()]
      }
    })
    const installed = await isSliceWalletCosignedPermissionInstalled({
      client,
      session: management
    })
    expect(reads).toEqual(deployed ? ["code", "multicall"] : ["code"])
    return installed
  }

  it("holds the exact key, co-signer and store modules in one batch after code", async () => {
    expect(await verify()).toBe(true)
  })

  it("refuses an undeployed account and a missing scoped hook", async () => {
    expect(await verify({ deployed: false })).toBe(false)
    expect(await verify({ hookInstalled: false })).toBe(false)
  })

  it("excludes an app grant without reading the chain", async () => {
    const policy = {
      account,
      chainId: base.id,
      calls: [createNativeTransferCallRule({ recipient: store })],
      grantKind: "generic",
      feeLimit: { allowance: 1n, periodSec: 86_400 },
      rateLimit: { count: 1, intervalSec: 60 },
      spendingLimits: [],
      validAfter: management.policy.validAfter,
      validUntil: management.policy.validUntil,
      version: 1
    } satisfies WalletPolicyDescriptor
    const client = createPublicClient({
      chain: base,
      transport: custom(
        {
          async request() {
            throw new Error("Unexpected RPC")
          }
        },
        { retryCount: 0 }
      )
    })
    expect(
      await isSliceWalletCosignedPermissionInstalled({
        client,
        session: {
          account,
          chainId: base.id,
          expiresAt: policy.validUntil,
          grantKind: policy.grantKind,
          policy,
          publicKey: management.publicKey,
          permissionId: getWalletPermissionId(policy, signerId),
          signerId
        }
      })
    ).toBe(false)
  })

  it("refuses another signer at the same four-byte id", async () => {
    expect(await verify({ stored: [store, coSigner, true] })).toBe(false)
  })

  it("refuses another co-signer", async () => {
    expect(await verify({ stored: [signerId, store, true] })).toBe(false)
  })

  it("refuses an uninitialized record", async () => {
    expect(await verify({ stored: [signerId, coSigner, false] })).toBe(false)
  })

  it("throws on an invalid nonce or failed signer read only for deployed accounts", async () => {
    await expect(verify({ nonce: null })).rejects.toThrow("install nonce")
    const stored = new Error("Signer read failed")
    await expect(verify({ stored })).rejects.toThrow(stored)
    expect(await verify({ deployed: false, stored })).toBe(false)
  })
})

describe("a key's co-signer", () => {
  it("is Slice's for a checkout or store-management key, and none for an app's grant", () => {
    expect(getSliceWalletSessionCoSigner(management)).toBe(coSigner)
    expect(getSliceWalletSessionCoSigner(checkout)).toBe(coSigner)
    expect(getSliceWalletSessionCoSigner({ grantKind: "generic" })).toBeNull()
  })

  it("refuses a co-signed key without one, or with the zero address, and an app's grant with one", () => {
    const { coSignerAddress: _coSignerAddress, ...withoutCoSigner } = management
    for (const session of [
      withoutCoSigner,
      { ...management, coSignerAddress: zeroAddress },
      { ...checkout, coSignerAddress: undefined }
    ]) {
      expect(() => getSliceWalletSessionCoSigner(session)).toThrow(
        "A checkout or store-management key needs Slice's co-signer."
      )
      // Nor is such a key ever installed.
      expect(() => encodeSliceWalletPermissionInstallCall(session)).toThrow(
        "needs Slice's co-signer"
      )
    }
    expect(() =>
      getSliceWalletSessionCoSigner({
        coSignerAddress: coSigner,
        grantKind: "generic"
      })
    ).toThrow("An app's grant has no co-signer.")
  })
})
