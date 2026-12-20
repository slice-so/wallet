import { describe, expect, test } from "bun:test"
import {
  type Address,
  concat,
  createPublicClient,
  custom,
  decodeFunctionData,
  type Hex,
  pad,
  size,
  slice,
  zeroHash
} from "viem"
import { base } from "viem/chains"
import { getSliceWalletAccountTargetChangeCalls } from "./accountTargetCalls"
import { parseSliceWalletBridgeRecord } from "./ceremony/protocol"
import { parseSliceWalletFrameRequest } from "./frame/protocol"
import { createSliceWalletPermissionAccount } from "./permissionAccount"
import {
  erc20TransferPermission,
  nativeTransferPermission,
  permit2AllowancePermission
} from "./permissions/builders"
import { parseSliceWalletAppPermissionIdentity } from "./protocol/appPermission"
import { getSliceCheckoutPermissionInstall } from "./protocol/execution/commerce/checkoutInstall"
import { assertSliceWalletFactoryArgs } from "./protocol/factoryValidation"
import {
  buildRecoveryPermissionInitConfig,
  buildSliceWalletPermissionEnableTypedData,
  buildSliceWalletPermissionInstallCalls,
  createSliceCheckoutPolicyDescriptor,
  createSliceStoreManagementPolicyDescriptor,
  createSliceWalletRecoveryGuardians,
  encodeSliceWalletAppGrantSignerData,
  encodeSliceWalletCheckoutPermissionInstallCall,
  encodeSliceWalletPermissionInstallCall,
  encodeSliceWalletSessionSigner,
  getSliceCheckoutPolicyDescriptors,
  getSliceWalletChainPolicy,
  getSliceWalletRecoveryPermissionGenerations,
  getSliceWalletSessionSignerId,
  getWalletPermissionId,
  getWalletPolicyHash,
  isAcceptedSliceRotationCall,
  isSliceWalletPermissionInstallCall,
  prepareSliceWalletExecutionGrant,
  resolveSliceWalletExecutionPolicy,
  type SliceWalletCheckoutGrant,
  type SliceWalletFrameSession,
  type SliceWalletProtocolValue,
  serializeWalletPolicyDescriptor,
  toWalletPermissionPolicies,
  type WalletGrantKind,
  type WalletPolicyDescriptor,
  walletPermissionPoliciesRefuseSignatures
} from "./protocol/index"
import {
  decodeKernelEnableSignature,
  encodeKernelInstallPackagesCall,
  getKernelPermissionInstalls,
  kernelModuleType,
  kernelValidationManagementAbi
} from "./protocol/kernel"
import { recordMulticalls } from "./protocol/test/recordMulticalls"
import { testOwnerKey } from "./protocol/test/testOwnerKey"
import { parseSliceWalletGrantPermissions } from "./provider/protocol"
import {
  buildRecoveryEnableTypedData,
  buildRecoveryPermissionInstallCalls
} from "./recovery"
import { getSliceWalletAccountCreation } from "./rotation/creation"

const account = "0x1111111111111111111111111111111111111111"
const recipient = "0x2222222222222222222222222222222222222222"
const token = "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913"
const chainId = base.id
const startsAt = 1_999_996_400
const expiresAt = 2_000_000_000
const grant = { account, chainId, expiresAt, startsAt } as const
const genericRequest = (limited: boolean) => ({
  expiry: expiresAt,
  permissions: [
    nativeTransferPermission({ recipient }),
    erc20TransferPermission({ recipient, token }),
    permit2AllowancePermission({ spender: recipient, token })
  ],
  spendingLimits: [
    { token: "native", amount: "unlimited" },
    limited
      ? { token, amount: "0x10", period: "day" }
      : { token, amount: "unlimited" }
  ]
})
const appOrigin = "https://shop.example"
const publicKey = encodeSliceWalletSessionSigner(`0x${"33".repeat(40)}`)
const signerId = getSliceWalletSessionSignerId(publicKey)
const key = { account, chainId, expiresAt, publicKey, signerId } as const
const { contracts } = getSliceWalletChainPolicy(chainId)
const weightedSigner = {
  address: contracts.weightedSigner.address,
  data: encodeSliceWalletAppGrantSignerData(publicKey)
}
const signers = {
  checkout: contracts.cosignedSessionSigner.address,
  generic: contracts.weightedSigner.address,
  management: contracts.cosignedSessionSigner.address
} satisfies Record<WalletGrantKind, Address>
const client = createPublicClient({
  chain: base,
  transport: custom({
    async request({ method }) {
      if (method === "eth_getCode") return "0x"
      throw new Error(`Unexpected RPC request: ${method}`)
    }
  })
})
const credential = {
  credentialIdHash: zeroHash,
  publicKey: testOwnerKey(`0x04${"44".repeat(64)}`)
}
const unexpectedSignature = async (): Promise<never> => {
  throw new Error("An estimate needs no signature.")
}

const executionSession = (
  policy: WalletPolicyDescriptor,
  checkout?: SliceWalletCheckoutGrant
) => {
  const grantKind = checkout === undefined ? "management" : "checkout"
  return prepareSliceWalletExecutionGrant({
    account,
    appOrigin,
    chainId,
    ...(checkout === undefined ? {} : { checkout }),
    coSignerAddress: recipient,
    expiresAt,
    grantKind,
    nonce: zeroHash,
    policy: resolveSliceWalletExecutionPolicy({
      grantKind,
      serializedPolicy: serializeWalletPolicyDescriptor(policy)
    }),
    publicKey
  }).session
}

const packagesOf = (data: Hex) =>
  decodeFunctionData({ abi: [kernelValidationManagementAbi[0]], data }).args[0]

const signerModules = (packages: ReturnType<typeof packagesOf>) =>
  packages.filter(({ moduleType }) => moduleType === kernelModuleType.signer)

/** Check the modules for this permission, excluding execution hooks. */
const checkInstall = async (session: SliceWalletFrameSession) => {
  const { grantKind, permissionId } = session
  const { calls } = await buildSliceWalletPermissionInstallCalls({
    account,
    client,
    session
  })
  const [call] = calls
  if (!call) throw new Error("Expected an install.")
  const packages = packagesOf(call.data)
  expect(signerModules(packages).map(({ module }) => module)).toEqual([
    signers[grantKind]
  ])
  const policies = packages
    .filter(({ moduleType }) => moduleType === kernelModuleType.policy)
    .map(({ internalData, module, moduleData }) => {
      expect(internalData).toBe(permissionId)
      expect(slice(moduleData, 0, 32)).toBe(pad(permissionId, { dir: "right" }))
      return {
        address: module,
        data: size(moduleData) === 32 ? ("0x" as const) : slice(moduleData, 32)
      }
    })
  if (grantKind === "generic") {
    expect(walletPermissionPoliciesRefuseSignatures(policies)).toBe(true)
    expect(policies).toContainEqual({
      address: contracts.denySignaturePolicy.address,
      data: "0x"
    })
  }

  const approval = await buildSliceWalletPermissionEnableTypedData({
    address: account,
    client,
    session
  })
  expect(approval.message.packages).toEqual(packages)
  if (grantKind === "checkout") {
    expect(encodeSliceWalletCheckoutPermissionInstallCall(session)).toEqual(
      call
    )
  }
  const wallet = await permissionAccount(session, approval.message.nonce)
  const enabled = decodeKernelEnableSignature(await wallet.getStubSignature())
  if (grantKind === "checkout") {
    expect(signerModules(enabled.packages)).toEqual(signerModules(packages))
    return
  }
  expect(enabled.packages).toEqual(packages)
}

const permissionAccount = (
  session: SliceWalletFrameSession,
  enableNonce: bigint
) => {
  const { grantKind } = session
  const common = {
    accountIndex: 0n,
    address: account,
    client,
    credential,
    enableNonce,
    enableSignature: "0x01",
    frameClient: { destroy: () => {}, request: unexpectedSignature },
    session
  } as const
  if (grantKind === "checkout") {
    return createSliceWalletPermissionAccount({
      ...common,
      mode: grantKind,
      checkoutCoSigner: {
        coSign: unexpectedSignature,
        createChallenge: unexpectedSignature
      },
      walletPermissionId: "checkout"
    })
  }
  return createSliceWalletPermissionAccount({
    ...common,
    ...(grantKind === "generic"
      ? { mode: grantKind }
      : {
          mode: grantKind,
          managementCoSigner: { coSign: unexpectedSignature },
          walletPermissionId: "management"
        })
  })
}

const rates = [{}, { rateLimit: { count: 2, intervalSec: 60 } }] as const
const sponsored = { feeLimit: { sponsor: recipient } }
const management = createSliceStoreManagementPolicyDescriptor(grant)
const checkoutPolicy = createSliceCheckoutPolicyDescriptor(grant)

describe("ERC-1271 refusal in the packages the account approves and installs", () => {
  for (const [payer, fee, networkFees] of [
    ["account", {}, null],
    ["sponsor then account", sponsored, null],
    ["sponsor alone", sponsored, { allowance: "0", periodSec: 86_400 }]
  ] as const)
    for (const rate of rates)
      for (const limited of [false, true])
        test(`generic, ${payer}, rate limit ${"rateLimit" in rate}, spending hook ${limited}`, async () => {
          const { policy } = parseSliceWalletGrantPermissions({
            account,
            chainId,
            networkFees,
            now: startsAt,
            params: [{ ...genericRequest(limited), ...fee, ...rate }]
          })
          expect(policy.grantKind).toBe("generic")
          await checkInstall({
            ...key,
            grantKind: policy.grantKind,
            permissionId: getWalletPermissionId(policy, signerId),
            policy
          })
        })

  for (const policy of [
    management,
    createSliceStoreManagementPolicyDescriptor({
      ...grant,
      operations: ["addProduct"],
      stores: [{ address: recipient, slicerId: 1n }]
    })
  ])
    for (const rate of rates)
      test(`management, selected stores ${!!policy.stores}, rate limit ${"rateLimit" in rate}`, async () => {
        await checkInstall(executionSession({ ...policy, ...rate }))
      })

  for (const [scope, options] of [
    ["any token", {}],
    ["native only", { tokenAddresses: [] }],
    ["listed tokens", { tokenAddresses: [token] }]
  ] as const)
    test(`checkout, ${scope}, with an allowance, new terms or held terms`, async () => {
      for (const policy of getSliceCheckoutPolicyDescriptors({
        ...grant,
        ...options
      }))
        for (const checkout of [
          { allowanceUsdMicros: "10000000" },
          {
            limits: { currency: "USD", daily: 10 },
            termsVersion: 1,
            termsSalt: zeroHash
          },
          { termsVersion: 1, termsHash: zeroHash }
        ] as const)
          await checkInstall(executionSession(policy, checkout))
    })
})

describe("caller-supplied permission data", () => {
  const policies = toWalletPermissionPolicies(management)

  const { policy: generic } = parseSliceWalletGrantPermissions({
    account,
    chainId,
    now: startsAt,
    params: [genericRequest(false)]
  })
  for (const baseSession of [
    { ...key, grantKind: "generic" as const },
    executionSession(management),
    executionSession(checkoutPolicy, { termsVersion: 1, termsHash: zeroHash })
  ])
    for (const policy of [generic, management, checkoutPolicy]) {
      if (baseSession.grantKind === policy.grantKind) continue
      const session = {
        ...baseSession,
        permissionId: getWalletPermissionId(policy, signerId),
        policy
      }
      const mismatch = `${session.grantKind} session with a ${policy.grantKind} policy`
      const error = "Wallet session kind does not match its policy."
      test(`permission install rejects a ${mismatch}`, () => {
        expect(() => encodeSliceWalletPermissionInstallCall(session)).toThrow(
          error
        )
      })
      test(`permission account rejects a ${mismatch}`, async () => {
        await expect(permissionAccount(session, 0n)).rejects.toThrow(error)
      })
    }

  test("wallet_grantPermissions rejects caller-supplied policies", () => {
    expect(() =>
      parseSliceWalletGrantPermissions({
        account,
        chainId,
        now: startsAt,
        params: [{ ...genericRequest(false), policies }]
      })
    ).toThrow("unknown field")
  })

  test("a frame request cannot supply policy modules or a signer module", () => {
    const read = (params: SliceWalletProtocolValue) =>
      parseSliceWalletFrameRequest({
        id: "session",
        method: "createSession",
        version: 1,
        params
      })
    const params = { policy: management, coSignerAddress: recipient }
    expect(() => read(params)).not.toThrow()
    for (const [field, value] of [
      ["policies", policies],
      ["signer", weightedSigner]
    ] as const) {
      const extra = { [field]: value }
      expect(() => read({ ...params, ...extra })).toThrow("unknown field")
      expect(() =>
        read({ ...params, policy: { ...management, ...extra } })
      ).toThrow("unknown field")
      expect(() =>
        resolveSliceWalletExecutionPolicy({
          grantKind: "management",
          serializedPolicy: {
            ...serializeWalletPolicyDescriptor(management),
            ...extra
          }
        })
      ).toThrow("unknown field")
    }
  })

  test("the ceremony and registry refuse a generic session carrying a co-signed policy", () => {
    const challenge = {
      account,
      chainId,
      grantKind: "generic",
      nonce: zeroHash,
      type: "slice-wallet:bridge-challenge",
      version: 1
    } as const
    for (const policy of [management, checkoutPolicy]) {
      const permissionId = getWalletPermissionId(policy, signerId)
      expect(() =>
        parseSliceWalletBridgeRecord(
          {
            nonce: challenge.nonce,
            origin: appOrigin,
            session: { ...key, grantKind: "generic", permissionId, policy },
            type: "slice-wallet:bridge-record",
            version: 1
          },
          challenge
        )
      ).toThrow("does not match its policy")
      expect(() =>
        parseSliceWalletAppPermissionIdentity({
          accountAddress: account,
          accountIndex: 0,
          appOrigin,
          chainId,
          permissionId,
          policy: serializeWalletPolicyDescriptor(policy),
          policyHash: getWalletPolicyHash(policy),
          signerAddress: signerId,
          signerPublicKey: publicKey
        })
      ).toThrow("Generic permission policy identity is inconsistent")
    }
  })

  test("a root-signed checkout or store install cannot substitute WeightedSigner", () => {
    for (const session of [
      executionSession(management),
      executionSession(checkoutPolicy, { termsVersion: 1, termsHash: zeroHash })
    ]) {
      const call = encodeSliceWalletPermissionInstallCall(session)
      expect(isSliceWalletPermissionInstallCall({ call, session })).toBe(true)
      const data = encodeKernelInstallPackagesCall(
        packagesOf(call.data).map((item) =>
          item.moduleType === kernelModuleType.signer
            ? {
                ...item,
                module: weightedSigner.address,
                moduleData: concat([
                  pad(session.permissionId, { dir: "right" }),
                  weightedSigner.data
                ])
              }
            : item
        )
      )
      expect(
        isSliceWalletPermissionInstallCall({ call: { ...call, data }, session })
      ).toBe(false)
      if (session.grantKind === "checkout") {
        const read = (data: Hex) =>
          getSliceCheckoutPermissionInstall(
            { data, target: account, value: 0n },
            chainId
          )
        expect(read(call.data)?.permissionId).toBe(session.permissionId)
        expect(read(data)).toBeNull()
      }
    }
  })
})

describe("recovery permission installs", () => {
  const recoveryGuardians = createSliceWalletRecoveryGuardians({
    keys: [
      { kind: "wallet", address: recipient },
      { kind: "recovery-code", leanSphincs: `0x${"55".repeat(40)}` },
      { kind: "passkey", publicKey: testOwnerKey(`0x04${"66".repeat(64)}`) }
    ],
    threshold: 2
  })

  test("checks all recovery modules together despite a small client batch size", async () => {
    const { client, requests } = recordMulticalls(() => pad("0x01"))
    const { calls } = await buildRecoveryPermissionInstallCalls({
      account,
      chainId,
      client,
      recoveryGuardians
    })
    expect(calls).toEqual([])
    expect(requests).toEqual([
      { method: "eth_getCode", block: "latest" },
      { method: "eth_call", block: "latest", calls: 3 }
    ])
  })

  test("direct installs, enable approvals and account changes keep the timelock", async () => {
    const generations = getSliceWalletRecoveryPermissionGenerations({
      chainId,
      recoveryGuardians
    })
    for (const [generation, permission] of generations.entries()) {
      expect(
        walletPermissionPoliciesRefuseSignatures(permission.policies)
      ).toBe(true)
      expect(permission.signer.address).toBe(contracts.weightedSigner.address)
      const packages = getKernelPermissionInstalls(permission)
      const params = { chainId, client, generation, recoveryGuardians }
      const { calls } = await buildRecoveryPermissionInstallCalls({
        ...params,
        account
      })
      expect(packagesOf(calls[0]?.data ?? "0x")).toEqual(packages)
      const approval = await buildRecoveryEnableTypedData({
        ...params,
        accountIndex: 0n,
        address: account,
        credential
      })
      expect(approval.message.packages).toEqual(packages)
      const owners = [credential]
      const change = getSliceWalletAccountTargetChangeCalls({
        account,
        chainId,
        next: {
          owners,
          recovery: { permissionId: permission.id, recoveryGuardians }
        },
        previous: { owners, recovery: null }
      })
      expect(change).toEqual(calls)
    }
  })

  test("a caller cannot replace the recovery timelock at creation or in a replayable change", async () => {
    const { initConfig } = await buildRecoveryPermissionInitConfig({
      chainId,
      recoveryGuardians,
      recoveryTimelock: { policyAddress: contracts.timestampPolicy.address }
    })
    expect(initConfig[1]?.module).toBe(contracts.timelockPolicy.address)
    const changed = initConfig.map((item, index) =>
      index === 1
        ? { ...item, module: contracts.timestampPolicy.address }
        : item
    )
    const creation = getSliceWalletAccountCreation({
      chainId,
      credential,
      index: 0n,
      initConfig: changed
    })
    await expect(
      assertSliceWalletFactoryArgs({ ...creation, chainId, client })
    ).rejects.toThrow("recovery init config is not canonical")
    const accepts = (packages: typeof initConfig) =>
      isAcceptedSliceRotationCall(
        {
          data: encodeKernelInstallPackagesCall(packages),
          target: account,
          value: 0n
        },
        { chainId, sender: account }
      )
    expect(accepts(initConfig)).toBe(true)
    expect(accepts(changed)).toBe(false)
  })
})
