import { describe, expect, test } from "bun:test"
import {
  type Address,
  createPublicClient,
  encodeFunctionData,
  getAddress,
  type Hex,
  http,
  keccak256
} from "viem"
import { anvil } from "viem/chains"
import { encodeSliceWalletRootValidatorData } from "./accountPrediction"
import { sliceWalletKernelAddresses } from "./constants"
import {
  assertSliceWalletFactoryArgs,
  getSliceWalletUserOperationFactoryArgs
} from "./factoryValidation"
import { sliceWalletKernelV4Ep09R1DeploymentProfileId } from "./kernel/deploymentProfiles"
import {
  decodeKernelStakerFactoryArgs,
  predictKernelAddress
} from "./kernel/factory"
import { getSliceWalletOwnerId } from "./ownerKey"
import {
  buildRecoveryPermissionInitConfig,
  createSliceWalletRecoveryGuardians
} from "./recovery"
import { getSliceWalletRootInstalls } from "./rootInstalls"
import { testOwnerKey } from "./test/testOwnerKey"
import { withUndeployedSliceFactories } from "./test/undeployedSliceFactories"
import type { SliceWalletRegisteredRootCredential } from "./types/account"
import type { SliceKernelInstall } from "./types/kernel"
import { encodeSliceWalletRootInstallData } from "./weightedRoot"

const kernelFactoryAbi = [
  {
    inputs: [
      {
        components: [
          { name: "moduleType", type: "uint256" },
          { name: "module", type: "address" },
          { name: "moduleData", type: "bytes" },
          { name: "internalData", type: "bytes" }
        ],
        name: "packages",
        type: "tuple[]"
      },
      { name: "nonce", type: "uint256" }
    ],
    name: "deploy",
    outputs: [{ name: "account", type: "address" }],
    stateMutability: "payable",
    type: "function"
  }
] as const

const credential = {
  credentialIdHash: `0x${"22".repeat(32)}`,
  // The owner's key: its passkey's, then its leanSPHINCS key.
  publicKey: testOwnerKey(`0x04${"11".repeat(32)}${"33".repeat(32)}`)
} as const satisfies SliceWalletRegisteredRootCredential
const client = createPublicClient({
  chain: anvil,
  transport: http("http://127.0.0.1:8545")
})
const recoverySigner =
  "0x0000000000000000000000000000000000000001" satisfies Address
const recoveryGuardians = createSliceWalletRecoveryGuardians({
  keys: [{ address: recoverySigner, kind: "wallet" }],
  threshold: 1
})
const recovery = await buildRecoveryPermissionInitConfig({ recoveryGuardians })
const creationRootData = encodeSliceWalletRootValidatorData(credential)
const rootInstalls = getSliceWalletRootInstalls({
  rootData: creationRootData,
  rootValidator: sliceWalletKernelAddresses.weightedValidator
})

const createFactoryData = ({
  accountIndex = 0,
  recoveryInstalls = recovery.initConfig.length,
  rootData = creationRootData,
  rootModule = sliceWalletKernelAddresses.weightedValidator,
  root = getSliceWalletRootInstalls({ rootData, rootValidator: rootModule })
}: {
  accountIndex?: number
  recoveryInstalls?: number
  root?: readonly SliceKernelInstall[]
  rootData?: Hex
  rootModule?: Address
} = {}) =>
  encodeFunctionData({
    abi: kernelFactoryAbi,
    args: [
      [...root, ...recovery.initConfig.slice(0, recoveryInstalls)],
      BigInt(accountIndex)
    ],
    functionName: "deploy"
  })

describe("Slice Wallet counterfactual factory validation", () => {
  test("accepts only pinned canonical KernelUUPS root deployments", async () => {
    for (const accountIndex of [0, 7, 31]) {
      const result = await assertSliceWalletFactoryArgs({
        client,
        factory: sliceWalletKernelAddresses.factory,
        factoryData: createFactoryData({ accountIndex })
      })
      // The creation names its owner by its id only, and its install hash
      // is the keccak of the root's install data.
      expect(result).toMatchObject({
        accountIndex,
        recoveryGuardians,
        recoveryPermissionId: recovery.permissionId,
        rootInstallHash: keccak256(creationRootData),
        rootOwners: [getAddress(getSliceWalletOwnerId(credential.publicKey))]
      })
      expect(result.initConfig).toEqual([...recovery.initConfig])
    }
  })

  test("reads the creation's own profile, never assuming the current one", async () => {
    const factoryData = createFactoryData({ accountIndex: 2 })
    const account = predictKernelAddress({
      factory: sliceWalletKernelAddresses.factory,
      implementation: sliceWalletKernelAddresses.implementation,
      nonce: 2n,
      packages: [...rootInstalls, ...recovery.initConfig]
    })
    const read = (given: { account?: Address; factoryVersion?: string }) =>
      assertSliceWalletFactoryArgs({
        client,
        factory: sliceWalletKernelAddresses.factory,
        factoryData,
        ...given
      })
    expect((await read({})).factoryVersion).toBe(
      sliceWalletKernelV4Ep09R1DeploymentProfileId
    )
    expect(
      (
        await read({
          account,
          factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId
        })
      ).factoryVersion
    ).toBe(sliceWalletKernelV4Ep09R1DeploymentProfileId)
    await expect(
      read({ account: "0x1111111111111111111111111111111111111111" })
    ).rejects.toThrow("does not derive the claimed account")
  })

  test("accepts a root-only account created without recovery", async () => {
    const result = await assertSliceWalletFactoryArgs({
      client,
      factory: sliceWalletKernelAddresses.factory,
      factoryData: createFactoryData({ accountIndex: 3, recoveryInstalls: 0 })
    })
    expect(result).toMatchObject({
      accountIndex: 3,
      initConfig: [],
      recoveryGuardians: null,
      recoveryPermissionId: null,
      rootOwners: [getAddress(getSliceWalletOwnerId(credential.publicKey))]
    })
  })

  test("rejects foreign factories, roots, partial recovery, and high indexes", async () => {
    const foreign =
      "0x0000000000000000000000000000000000000002" satisfies Address
    await expect(
      assertSliceWalletFactoryArgs({
        chainId: 8453,
        client,
        factory: foreign,
        factoryData: createFactoryData()
      })
    ).rejects.toThrow("pinned KernelUUPS factory")
    await expect(
      assertSliceWalletFactoryArgs({
        client,
        factory: sliceWalletKernelAddresses.factory,
        factoryData: createFactoryData({ rootModule: foreign })
      })
    ).rejects.toThrow("canonical Slice root")
    // A root under any salt but the creation's is no account's creation.
    await expect(
      assertSliceWalletFactoryArgs({
        client,
        factory: sliceWalletKernelAddresses.factory,
        factoryData: createFactoryData({
          rootData: encodeSliceWalletRootInstallData({
            owners: [credential],
            salt: `0x${"01".repeat(32)}`
          })
        })
      })
    ).rejects.toThrow("canonical Slice root")
    // The owners on the validator itself, one of the installs missing, two
    // swapped, or a module of someone else's among them: accounts no Slice
    // creation makes.
    const [validator, fallback, hook, owners] = rootInstalls
    for (const root of [
      [{ ...validator, moduleData: creationRootData }],
      [validator, fallback, owners],
      [validator, hook, fallback, owners],
      [validator, { ...fallback, module: foreign }, hook, owners],
      [
        validator,
        { ...fallback, internalData: owners.internalData },
        hook,
        owners
      ],
      [validator, fallback, { ...hook, module: foreign }, owners],
      [
        validator,
        fallback,
        { ...hook, internalData: fallback.internalData },
        owners
      ],
      [validator, fallback, hook, { ...owners, internalData: "0xe9ae5c5300" }]
    ] as const)
      await expect(
        assertSliceWalletFactoryArgs({
          client,
          factory: sliceWalletKernelAddresses.factory,
          factoryData: createFactoryData({ root })
        })
      ).rejects.toThrow("canonical Slice root")
    for (const recoveryInstalls of [1, 2]) {
      await expect(
        assertSliceWalletFactoryArgs({
          client,
          factory: sliceWalletKernelAddresses.factory,
          factoryData: createFactoryData({ recoveryInstalls })
        })
      ).rejects.toThrow("recovery init config")
    }
    await expect(
      assertSliceWalletFactoryArgs({
        client,
        factory: sliceWalletKernelAddresses.factory,
        factoryData: createFactoryData({ accountIndex: 32 })
      })
    ).rejects.toThrow("account index")
  })

  test("reads a proof's KernelFactory call, never the Staker's", async () => {
    const staker = getSliceWalletUserOperationFactoryArgs({
      chainId: anvil.id,
      factory: sliceWalletKernelAddresses.factory,
      factoryData: createFactoryData()
    })
    if (staker === null) throw new Error("Anvil has a Slice Staker.")
    await expect(
      assertSliceWalletFactoryArgs({ client, ...staker })
    ).rejects.toThrow("pinned KernelUUPS factory")
  })

  test("routes a proof's deployment through the chain's Slice Staker", () => {
    const factoryData = createFactoryData()
    for (const [chainId, staker] of [
      [anvil.id, "0x9D5Bf6104639B9B7Ea2a36e244b64C2C2b92a929"],
      // Base's, deployed by Slice on 2026-11-12.
      [8453, "0x6A050D4D492735F8CDec62fdB118FDbeA59daAff"]
    ] as const) {
      const operation = getSliceWalletUserOperationFactoryArgs({
        chainId,
        factory: sliceWalletKernelAddresses.factory,
        factoryData
      })
      if (operation === null) throw new Error("Expected a Slice Staker.")
      expect(operation.factory).toBe(staker)
      expect(decodeKernelStakerFactoryArgs({ ...operation, staker })).toEqual({
        factory: sliceWalletKernelAddresses.factory,
        factoryData
      })
      expect(
        decodeKernelStakerFactoryArgs({
          factory: sliceWalletKernelAddresses.factory,
          factoryData,
          staker
        })
      ).toBeNull()
    }
  })

  test("names no UserOperation deployment where the chain has no Slice Staker", async () => {
    await withUndeployedSliceFactories(8453, () =>
      expect(
        getSliceWalletUserOperationFactoryArgs({
          chainId: 8453,
          factory: sliceWalletKernelAddresses.factory,
          factoryData: createFactoryData()
        })
      ).toBeNull()
    )
  })
})
