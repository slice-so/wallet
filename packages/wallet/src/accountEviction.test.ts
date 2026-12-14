import { describe, expect, test } from "bun:test"
import {
  type Address,
  decodeAbiParameters,
  decodeFunctionData,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex,
  pad,
  zeroAddress
} from "viem"
import {
  getSliceWalletAccountEvictions,
  sliceWalletAccountEvictionPermissionLimit,
  withSliceWalletAccountEvictionScope
} from "./accountEviction"
import { buildSliceWalletAccountTargetCalls } from "./accountTargetCalls"
import { sliceWalletKernelAddresses } from "./protocol/constants"
import { getSliceWalletEvictableModules } from "./protocol/evictableModules"
import { classifySliceSmartAccountCall } from "./protocol/execution/utils/sliceCallPolicy"
import {
  encodeKernelInstallPackagesCall,
  kernelAccountAbi,
  kernelValidationManagementAbi
} from "./protocol/kernel"
import {
  encodeSliceWalletAccountStateRead,
  SliceWalletAccountStateScopeError
} from "./rotation/state"
import {
  account,
  chainId,
  chainWith,
  creation,
  firstRecovery,
  markerNames,
  nameOf,
  nextRecovery,
  recoveryUninstall,
  stateFor,
  target
} from "./rotation/test/accountTargetWorld"
import type {
  SliceWalletAccountChangeScope,
  SliceWalletAccountStateWithoutDigest
} from "./types/rotation"

const [parentExecutor = zeroAddress] =
  getSliceWalletEvictableModules(chainId).executors
const [grantPolicy = zeroAddress] =
  getSliceWalletEvictableModules(chainId).grantSignaturePolicies
const [domainPolicy = zeroAddress] =
  getSliceWalletEvictableModules(chainId).domainSignaturePolicies
const { gasPolicy, scopedCallPolicy, timelockPolicy, weightedSigner } =
  sliceWalletKernelAddresses

const emptyScope: SliceWalletAccountChangeScope = {
  guardians: [],
  keys: [],
  owners: [],
  permissionIds: ["0x0000000b"],
  proposals: []
}

type Held =
  SliceWalletAccountStateWithoutDigest["permissions"] extends ReadonlyMap<
    string,
    infer Permission
  >
    ? Permission
    : never

const grantSigning = (overrides: Partial<Held> = {}): Held => ({
  installed: true,
  policies: [grantPolicy],
  signer: weightedSigner,
  signerWeight: 1,
  unused: false,
  ...overrides
})

const stateOf = ({
  deployed = true,
  executors = [],
  permissions = {}
}: {
  deployed?: boolean
  executors?: readonly Address[]
  permissions?: Record<string, Held>
}): SliceWalletAccountStateWithoutDigest => ({
  chainId,
  deployed,
  executors,
  installNonceFloor: 0n,
  installNonces: new Map(),
  nonces: new Map(),
  pendingProposals: [],
  permissions: new Map(Object.entries(permissions)),
  root: {
    configuration: "0x",
    installHash: "0x",
    owners: [],
    removed: [],
    threshold: 1,
    totalWeight: 1,
    validationId: null
  }
})

/** An uninstall's module type, module, and the data Kernel hands it. */
const uninstallOf = (data: Hex) => {
  const decoded = decodeFunctionData({ abi: kernelAccountAbi, data })
  if (decoded.functionName !== "uninstallModule")
    throw new Error(`${decoded.functionName} is no uninstall.`)
  const [moduleType, module, deInitData] = decoded.args
  const [moduleData, internalData] = decodeAbiParameters(
    [{ type: "bytes" }, { type: "bytes" }],
    deInitData
  )
  return { internalData, moduleData, moduleType, module }
}

describe("what a change reads to evict", () => {
  test("names Slice's ParentExecutor and at most four grant-signing permissions besides the scope", () => {
    const scope = withSliceWalletAccountEvictionScope(emptyScope, {
      account,
      chainIds: [chainId, 10],
      permissionIds: [
        "0x0000000A",
        "0x00000001",
        "0x00000002",
        "0x00000003",
        "0x00000004"
      ]
    })
    expect(scope.executors).toEqual([parentExecutor.toLowerCase() as Address])
    expect(sliceWalletAccountEvictionPermissionLimit).toBe(4)
    expect(scope.permissionIds).toEqual([
      "0x00000001",
      "0x00000002",
      "0x00000003",
      "0x0000000a",
      "0x0000000b"
    ])
    // The rest of the scope reads as it did.
    expect({ ...scope, executors: [], permissionIds: [] }).toEqual({
      ...emptyScope,
      executors: [],
      permissionIds: []
    })
  })

  test("leaves out what one state read can't hold, the permissions first", () => {
    const idOf = (index: number) =>
      `0x${(index + 0x100).toString(16).padStart(8, "0")}` as Hex
    const fits = (scope: SliceWalletAccountChangeScope) => {
      try {
        encodeSliceWalletAccountStateRead({ account, scope })
        return true
      } catch (error) {
        if (error instanceof SliceWalletAccountStateScopeError) return false
        throw error
      }
    }
    const scopeOf = (count: number): SliceWalletAccountChangeScope => ({
      ...emptyScope,
      permissionIds: Array.from({ length: count }, (_, index) => idOf(index))
    })
    // The most permissions a read holds beside the link's read.
    let count = 0
    while (fits({ ...scopeOf(count + 1), executors: [parentExecutor] }))
      count += 1
    const grants = ["0x0000000a", "0x0000000c"] as const
    // Room for the link alone: the permissions wait.
    expect(
      withSliceWalletAccountEvictionScope(scopeOf(count), {
        account,
        chainIds: [chainId],
        permissionIds: [...grants]
      })
    ).toEqual({
      ...scopeOf(count),
      executors: [parentExecutor.toLowerCase() as Address]
    })
    // No room even for the link: the scope as it was.
    expect(
      withSliceWalletAccountEvictionScope(scopeOf(count + 1), {
        account,
        chainIds: [chainId],
        permissionIds: [...grants]
      })
    ).toEqual(scopeOf(count + 1))
  })
})

describe("what a change evicts on a chain", () => {
  test("uninstalls an installed ParentExecutor, with no data", () => {
    const [eviction, ...rest] = getSliceWalletAccountEvictions({
      account,
      chainId,
      state: stateOf({ executors: [parentExecutor] })
    })
    expect(rest).toEqual([])
    expect(eviction).toEqual({
      calls: [
        {
          data: encodeFunctionData({
            abi: kernelAccountAbi,
            args: [
              2n,
              parentExecutor,
              encodeAbiParameters(
                [{ type: "bytes" }, { type: "bytes" }],
                ["0x", "0x"]
              )
            ],
            functionName: "uninstallModule"
          }),
          to: account,
          value: 0n
        }
      ],
      kind: "parent",
      module: parentExecutor
    })
  })

  test("uninstalls a permission's policies, then its signer, under its id", () => {
    const evictions = getSliceWalletAccountEvictions({
      account,
      chainId,
      permissionIds: ["0x0000000A"],
      state: stateOf({
        permissions: {
          "0x0000000a": grantSigning({ policies: [gasPolicy, grantPolicy] })
        }
      })
    })
    expect(evictions.map(({ kind }) => kind)).toEqual(["permission"])
    const [eviction] = evictions
    if (eviction?.kind !== "permission") throw new Error("No eviction.")
    expect(eviction.permissionId).toBe("0x0000000a")
    const id = pad("0x0000000a", { dir: "right", size: 32 })
    // Policies last installed first, then the signer with its selector.
    expect(eviction.calls.map(({ data }) => uninstallOf(data))).toEqual([
      {
        internalData: "0x0000000a",
        moduleData: id,
        moduleType: 5n,
        module: grantPolicy
      },
      {
        internalData: "0x0000000a",
        moduleData: id,
        moduleType: 5n,
        module: gasPolicy
      },
      {
        internalData: "0x0000000ae9ae5c53",
        moduleData: id,
        moduleType: 6n,
        module: weightedSigner
      }
    ])
    expect(
      eviction.calls.every(({ to, value }) => to === account && value === 0n)
    ).toBe(true)
  })

  test("uninstalls the permissions it is given of any of Slice's policies, a recovery method's and a message-signing one's alike, in their order", () => {
    const evictions = getSliceWalletAccountEvictions({
      account,
      chainId,
      permissionIds: ["0x00000002", "0x00000003"],
      state: stateOf({
        permissions: {
          "0x00000002": grantSigning({
            policies: [scopedCallPolicy, timelockPolicy],
            signerWeight: 16
          }),
          "0x00000003": grantSigning({ policies: [domainPolicy] })
        }
      })
    })
    expect(
      evictions.map((eviction) => ({
        modules: eviction.calls.map(({ data }) => uninstallOf(data).module),
        permissionId: eviction.kind === "permission" && eviction.permissionId
      }))
    ).toEqual([
      {
        modules: [timelockPolicy, scopedCallPolicy, weightedSigner],
        permissionId: "0x00000002"
      },
      { modules: [domainPolicy, weightedSigner], permissionId: "0x00000003" }
    ])
  })

  test("leaves what isn't installed or holds a module whose uninstall it can't bound", () => {
    const permissions: Record<string, Held> = {
      // Uninstalled already.
      "0x00000001": grantSigning({ installed: false }),
      // No policy: nothing Slice's bounds it.
      "0x00000002": grantSigning({ policies: [] }),
      // A scoped execution hook.
      "0x00000003": grantSigning({
        hook: sliceWalletKernelAddresses.spendingLimitHook
      }),
      // A signer that isn't Slice's.
      "0x00000004": grantSigning({
        signer: "0x000000000000000000000000000000000000dEaD"
      }),
      // More WeightedSigner members than its gas covers.
      "0x00000005": grantSigning({ signerWeight: 17 }),
      // A policy that isn't Slice's.
      "0x00000006": grantSigning({
        policies: [grantPolicy, "0x000000000000000000000000000000000000bEEF"]
      }),
      // Its total weight unread.
      "0x00000007": grantSigning({ signerWeight: undefined })
    }
    expect(
      getSliceWalletAccountEvictions({
        account,
        chainId,
        permissionIds: Object.keys(permissions) as Hex[],
        state: stateOf({
          executors: ["0x000000000000000000000000000000000000cafE"],
          permissions
        })
      })
    ).toEqual([])
    // A permission the index didn't name stays, whatever it is.
    expect(
      getSliceWalletAccountEvictions({
        account,
        chainId,
        state: stateOf({ permissions: { "0x00000008": grantSigning() } })
      })
    ).toEqual([])
  })

  test("evicts nothing where the account has no code", () => {
    expect(
      getSliceWalletAccountEvictions({
        account,
        chainId,
        permissionIds: ["0x00000001"],
        state: stateOf({
          deployed: false,
          executors: [parentExecutor],
          permissions: { "0x00000001": grantSigning() }
        })
      })
    ).toEqual([])
  })

  test("are calls the relayer and Slice ID's paymaster take as the account's own administration, and only as removals", () => {
    const evictions = getSliceWalletAccountEvictions({
      account,
      chainId,
      permissionIds: ["0x00000001", "0x00000002", "0x00000003"],
      state: stateOf({
        executors: [parentExecutor],
        permissions: {
          "0x00000001": grantSigning(),
          "0x00000002": grantSigning({ policies: [domainPolicy] }),
          "0x00000003": grantSigning({
            policies: [scopedCallPolicy, timelockPolicy]
          })
        }
      })
    })
    const calls = evictions.flatMap((eviction) => eviction.calls)
    expect(calls).toHaveLength(8)
    for (const call of calls)
      expect(
        classifySliceSmartAccountCall(
          { data: call.data, target: call.to, value: call.value },
          { allowAccountAdministration: true, chainId, sender: account }
        )
      ).toBe("account")
    // Installing the same link is no administration it takes.
    const install = encodeKernelInstallPackagesCall([
      {
        internalData: "0x",
        module: parentExecutor,
        moduleData: encodeAbiParameters(
          [{ type: "address" }, { type: "uint256" }],
          ["0x000000000000000000000000000000000000bEEF", 0n]
        ),
        moduleType: 2n
      }
    ])
    expect(
      classifySliceSmartAccountCall(
        { data: install, target: account, value: 0n },
        { allowAccountAdministration: true, chainId, sender: account }
      )
    ).not.toBe("account")
    expect(
      decodeFunctionData({ abi: kernelValidationManagementAbi, data: install })
        .functionName
    ).toBe("installModule")
  })
})

describe("evictions in a chain's batch", () => {
  const evictionOf = (count: number) => ({
    calls: Array.from({ length: count }, () => ({
      data: encodeFunctionData({
        abi: kernelAccountAbi,
        args: [
          2n,
          parentExecutor,
          encodeAbiParameters(
            [{ type: "bytes" }, { type: "bytes" }],
            ["0x", "0x"]
          )
        ],
        functionName: "uninstallModule"
      }),
      to: account,
      value: 0n
    }))
  })
  /** What a call does: an eviction, or `nameOf`'s name. */
  const labelOf = (call: Parameters<typeof nameOf>[0]) => {
    const name = nameOf(call)
    return name === "uninstall:undefined" ? "evict" : name
  }

  test("ride after the change's steps and before the markers, each whole, where the batch has room", async () => {
    const chain = chainWith([])
    const of = target({ recovery: nextRecovery, version: 2 })
    const { state } = await stateFor(chain, of)
    const built = buildSliceWalletAccountTargetCalls({
      chainId,
      creation,
      // Three calls, then four that don't fit beside them, then one.
      evictions: [evictionOf(3), evictionOf(4), evictionOf(1)],
      recoveryMethods: [firstRecovery, nextRecovery],
      state,
      target: of
    })
    expect(built.final).toBe(true)
    // The recovery's uninstall (3) and install (1) and the markers (2)
    // leave room for four of the ten calls.
    expect(built.operations.map((operation) => operation.map(labelOf))).toEqual(
      [
        [
          ...recoveryUninstall,
          "installModule",
          "evict",
          "evict",
          "evict",
          "evict",
          ...markerNames
        ]
      ]
    )
  })

  test("are a chain's whole operation where it is in line, with the markers it lacks", async () => {
    const chain = chainWith([])
    const of = target()
    const unmarked = buildSliceWalletAccountTargetCalls({
      chainId,
      creation,
      evictions: [evictionOf(1)],
      recoveryMethods: [firstRecovery, nextRecovery],
      state: (await stateFor(chain, of)).state,
      target: of
    })
    expect(unmarked.marked).toBe(false)
    expect(
      unmarked.operations.map((operation) => operation.map(labelOf))
    ).toEqual([["evict", ...markerNames]])
    // Marked with the target already: the eviction alone.
    if (!chain.execute([...unmarked.markers]))
      throw new Error("The markers were not set.")
    const marked = buildSliceWalletAccountTargetCalls({
      chainId,
      creation,
      evictions: [evictionOf(1)],
      recoveryMethods: [firstRecovery, nextRecovery],
      state: (await stateFor(chain, of)).state,
      target: of
    })
    expect(marked.marked).toBe(true)
    expect(
      marked.operations.map((operation) => operation.map(labelOf))
    ).toEqual([["evict"]])
  })

  test("are left out where the change's steps take more than one batch", async () => {
    const chain = chainWith([])
    const of = target({ recovery: nextRecovery, version: 2 })
    const { state } = await stateFor(chain, of)
    const built = buildSliceWalletAccountTargetCalls({
      chainId,
      creation,
      evictions: [evictionOf(1)],
      limit: 5,
      recoveryMethods: [firstRecovery, nextRecovery],
      state,
      target: of
    })
    expect(built.final).toBe(false)
    expect(built.operations.flat().map(labelOf)).not.toContain("evict")
  })
})
