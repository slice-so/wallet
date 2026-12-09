import { describe, expect, test } from "bun:test"
import { parentExecutorAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  concat,
  decodeAbiParameters,
  decodeFunctionData,
  encodeAbiParameters,
  getAddress,
  hashTypedData,
  keccak256,
  pad,
  parseAbi,
  slice,
  stringToHex,
  zeroHash
} from "viem"
import { anvil } from "viem/chains"
import { kernelFactoryAbi } from "./protocol/kernel/abi"
import {
  kernelModuleType,
  kernelSingleExecutionMode
} from "./protocol/kernel/constants"
import { resolveSliceWalletDeploymentProfile } from "./protocol/kernel/deploymentProfiles"
import { predictKernelAddress } from "./protocol/kernel/factory"
import {
  getKernelTypedDataSignHash,
  getKernelTypedDataSignTypeHash,
  readKernelTypedDataSignTail
} from "./protocol/kernel/typedDataSign"
import { getSliceWalletSignerId } from "./protocol/ownerKey"
import {
  encodeSliceWalletSessionSigner,
  generateSliceWalletSessionKey,
  verifySliceWalletSessionSignature
} from "./protocol/sessionKey"
import {
  readSliceWalletKeyApproval,
  sliceWalletWeightedSignerInstallParameters
} from "./protocol/weightedApproval"
import { readSliceWalletRootInstallData } from "./protocol/weightedRoot"
import {
  createSliceWalletServiceAccount,
  getSliceWalletGrantRoot,
  getSliceWalletServiceAccount,
  getSliceWalletServiceAccountReplacementCalls,
  parseSliceWalletServiceAccountSignature,
  sliceWalletRetiredServiceAccountKey
} from "./serviceAccount"

const chainId = anvil.id
const { addresses } = resolveSliceWalletDeploymentProfile()
const parent = getAddress("0x00000000000000000000000000000000000a11ce")
const limits = {
  maxRemainingDelegations: 3,
  maxRequestValiditySeconds: 60,
  maxSessionSeconds: 30 * 24 * 60 * 60
}
const audienceScopes = [
  { audience: "https://id-registry.slice.so", scopes: ["id:session:manage"] },
  { audience: "https://api.slice.so", scopes: ["base", "id:session:manage"] }
]
const hashText = (value: string) => keccak256(stringToHex(value))
const delegationTypes = {
  AudienceScope: [
    { name: "audience", type: "string" },
    { name: "scopes", type: "string[]" }
  ],
  Delegation: [
    { name: "issuer", type: "string" },
    { name: "delegate", type: "string" },
    { name: "audienceScopes", type: "AudienceScope[]" },
    { name: "id", type: "bytes32" },
    { name: "epoch", type: "uint64" },
    { name: "validAfter", type: "uint64" },
    { name: "validUntil", type: "uint64" },
    { name: "maxRequestValiditySeconds", type: "uint32" },
    { name: "remainingDelegations", type: "uint32" },
    { name: "delegateProfile", type: "string" },
    { name: "requiredComponents", type: "string[]" },
    { name: "parentGrantHash", type: "bytes32" }
  ]
} as const
const grantDomain = {
  chainId,
  name: "ERC-8128 Delegation",
  verifyingContract: "0xb834E10D8CD7B7dC0b1CA71fe8522262591eEFB0",
  version: "1"
} as const
/** An ERC-8395 grant's typed data, as `@slicekit/erc8128` gives it. */
const grantOf = (account: Address) =>
  ({
    domain: grantDomain,
    message: {
      audienceScopes: [
        { audience: "https://api.slice.so", scopes: ["base"] },
        {
          audience: "https://id-registry.slice.so",
          scopes: ["id:session:manage"]
        }
      ],
      delegate:
        "urn:ietf:params:oauth:jwk-thumbprint:sha-256:0000000000000000000000000000000000000000000",
      delegateProfile: "ML-DSA-44",
      epoch: 0n,
      id: keccak256("0x01"),
      issuer: `eip155:${chainId}:${account}`,
      maxRequestValiditySeconds: 60,
      parentGrantHash: zeroHash,
      remainingDelegations: 0,
      requiredComponents: ["@method", "@authority"],
      validAfter: 1_800_000_000n,
      validUntil: 1_800_000_000n + 30n * 86_400n
    },
    primaryType: "Delegation",
    types: delegationTypes
  }) as const

const slotParameters = [
  { name: "nestedTypeHash", type: "bytes32" },
  { name: "replayable", type: "bool" },
  { name: "fields", type: "bytes32[11]" },
  { name: "entries", type: "bytes32[]" }
] as const

describe("a service account", () => {
  test("is created at index 0 with its grant root and its parent's link, its address following each", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = getSliceWalletServiceAccount({
      audienceScopes,
      limits,
      parent,
      signer: key.publicKey
    })
    expect(service.factory).toBe(addresses.factory)
    const { args, functionName } = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: service.factoryData
    })
    if (functionName !== "deploy") throw new Error("Not a deploy call.")
    const [packages, index] = args
    expect(index).toBe(0n)
    expect(packages.map(({ module }) => module)).toEqual([
      addresses.grantSignaturePolicy,
      addresses.weightedSigner,
      addresses.parentExecutor
    ])
    expect(packages.map(({ moduleType }) => moduleType)).toEqual([
      kernelModuleType.policy,
      kernelModuleType.signer,
      kernelModuleType.executor
    ])
    const id = service.root.id
    // The policy: no expiry, the lists by distinct hash in ascending order.
    const [validUntil, grantLimits] = decodeAbiParameters(
      [
        { type: "uint48" },
        {
          components: [
            { name: "anyAudience", type: "bool" },
            { name: "audiences", type: "bytes32[]" },
            { name: "anyScope", type: "bool" },
            { name: "scopes", type: "bytes32[]" },
            { name: "maxSessionSeconds", type: "uint64" },
            { name: "maxRequestValiditySeconds", type: "uint32" },
            { name: "maxRemainingDelegations", type: "uint32" }
          ],
          type: "tuple"
        }
      ],
      slice(packages[0]?.moduleData ?? "0x", 32)
    )
    expect(validUntil).toBe(2 ** 48 - 1)
    expect(grantLimits).toEqual({
      anyAudience: false,
      anyScope: false,
      audiences: [
        hashText("https://api.slice.so"),
        hashText("https://id-registry.slice.so")
      ].sort(),
      maxRemainingDelegations: 3,
      maxRequestValiditySeconds: 60,
      maxSessionSeconds: 2_592_000n,
      scopes: [hashText("base"), hashText("id:session:manage")].sort()
    })
    // The signer: the key alone, at weight 1 of 1, no salt.
    const signerData = slice(packages[1]?.moduleData ?? "0x", 32)
    expect(
      decodeAbiParameters(
        sliceWalletWeightedSignerInstallParameters,
        signerData
      )
    ).toEqual([[getSliceWalletSignerId(key.publicKey)], [1], 1, zeroHash])
    expect(service.root.configurationHash).toBe(keccak256(signerData))
    expect(packages[0]?.moduleData.slice(0, 66)).toBe(
      pad(id, { dir: "right", size: 32 })
    )
    expect(packages[0]?.internalData).toBe(id)
    expect(id).toBe(
      slice(
        keccak256(
          concat([slice(packages[0]?.moduleData ?? "0x", 32), signerData])
        ),
        0,
        4
      )
    )
    expect(
      decodeAbiParameters(
        [{ type: "address" }, { type: "uint256" }],
        packages[2]?.moduleData ?? "0x"
      )
    ).toEqual([parent, 0n])
    expect(service.account).toBe(
      predictKernelAddress({
        factory: addresses.factory,
        implementation: addresses.implementation,
        nonce: 0n,
        packages
      })
    )

    const other = await generateSliceWalletSessionKey()
    const accounts = new Set([
      service.account,
      getSliceWalletServiceAccount({
        audienceScopes,
        limits,
        parent,
        signer: other.publicKey
      }).account,
      getSliceWalletServiceAccount({
        audienceScopes,
        limits,
        parent: "0x00000000000000000000000000000000000b0b00",
        signer: key.publicKey
      }).account,
      getSliceWalletServiceAccount({
        audienceScopes: [
          ...audienceScopes,
          { audience: "https://id.slice.so", scopes: [] }
        ],
        limits,
        parent,
        signer: key.publicKey
      }).account
    ])
    expect(accounts.size).toBe(4)
    // The order and repetition of the lists don't change it.
    expect(
      getSliceWalletServiceAccount({
        audienceScopes: [...audienceScopes].reverse(),
        limits,
        parent,
        signer: key.publicKey
      }).account
    ).toBe(service.account)
  })

  test("signs a grant as its root: in ERC-6492 with its creation undeployed, plainly once deployed", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      limits,
      parent,
      privateKey: key.privateKey
    })
    const grant = grantOf(service.account)
    const wrapped = await service.signTypedData(grant)
    const parsed = parseSliceWalletServiceAccountSignature({
      account: service.account,
      limits,
      signature: wrapped
    })
    expect(parsed?.creation).toEqual({
      audiences: [
        hashText("https://api.slice.so"),
        hashText("https://id-registry.slice.so")
      ].sort(),
      parent,
      permissionId: service.root.id,
      scopes: [hashText("base"), hashText("id:session:manage")].sort()
    })
    expect(parsed?.signer).toBe(key.publicKey)
    const plain = await service.signTypedData(grant, { deployed: true })
    expect(parsed?.signature).toBe(plain)
    expect(
      parseSliceWalletServiceAccountSignature({
        account: service.account,
        limits,
        signature: plain
      })
    ).toEqual({ creation: null, signature: plain, signer: key.publicKey })

    // Kernel's root type, the policy's slot and the key's approval, a tail.
    const read = readKernelTypedDataSignTail(plain)
    if (read === null) throw new Error("No TypedDataSign tail.")
    expect(slice(read.signature, 0, 1)).toBe("0x00")
    const [[slot, approval]] = decodeAbiParameters(
      [{ type: "bytes[]" }],
      slice(read.signature, 1)
    )
    if (slot === undefined || approval === undefined)
      throw new Error("Two signatures.")
    const kernelHash = getKernelTypedDataSignHash({
      account: service.account,
      chainId,
      ...read
    })
    // What GrantSignaturePolicy rebuilds from the slot is Kernel's hash.
    const [nestedTypeHash, replayable, fields, entries] = decodeAbiParameters(
      slotParameters,
      slot
    )
    expect(replayable).toBe(false)
    expect(nestedTypeHash).toBe(getKernelTypedDataSignTypeHash(read))
    expect(entries).toEqual([
      hashText("https://api.slice.so"),
      pad("0x01"),
      hashText("base"),
      hashText("https://id-registry.slice.so"),
      pad("0x01"),
      hashText("id:session:manage")
    ])
    expect(fields[0]).toBe(hashText(grant.message.issuer))
    expect(fields[9]).toBe(
      keccak256(concat([hashText("@method"), hashText("@authority")]))
    )
    expect(
      keccak256(concat(["0x1901", read.appDomainSeparator, read.contents]))
    ).toBe(hashTypedData(grant))
    const { signature, signer } = readSliceWalletKeyApproval(approval)
    expect(signer).toBe(key.publicKey)
    const approvalHash = hashTypedData({
      domain: {
        name: "WeightedSigner",
        verifyingContract: addresses.weightedSigner,
        version: "0.0.1"
      },
      message: {
        configurationHash: service.root.configurationHash,
        hash: kernelHash,
        id: pad(service.root.id, { dir: "right", size: 32 })
      },
      primaryType: "WeightedMessage",
      types: {
        WeightedMessage: [
          { name: "id", type: "bytes32" },
          { name: "hash", type: "bytes32" },
          { name: "configurationHash", type: "bytes32" }
        ]
      }
    })
    expect(
      verifySliceWalletSessionSignature({
        hash: approvalHash,
        signature,
        signer: key.publicKey
      })
    ).toBe(true)
  })

  test("signs as its address once its key replaced another, plainly", async () => {
    const key = await generateSliceWalletSessionKey()
    const account: Address = "0x00000000000000000000000000000000000ac0de"
    const service = createSliceWalletServiceAccount({
      account,
      audienceScopes,
      chainId,
      limits,
      privateKey: key.privateKey
    })
    expect(service.account).toBe(account)
    expect(service.creation).toBeNull()
    const signature = await service.signTypedData(grantOf(account))
    expect(
      parseSliceWalletServiceAccountSignature({ account, limits, signature })
    ).toEqual({ creation: null, signature, signer: key.publicKey })
  })

  test("signs nothing but an ERC-8395 grant", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      limits,
      parent,
      privateKey: key.privateKey
    })
    await expect(
      service.signTypedData({
        domain: grantDomain,
        message: { audience: "https://api.example" },
        primaryType: "Grant",
        types: { Grant: [{ name: "audience", type: "string" }] }
      })
    ).rejects.toThrow("only ERC-8395 grants")
    // The grant's members under another type hash differently on chain.
    const grant = grantOf(service.account)
    await expect(
      service.signTypedData({
        ...grant,
        types: {
          ...delegationTypes,
          Delegation: delegationTypes.Delegation.slice(0, 11)
        }
      })
    ).rejects.toThrow()
  })

  test("a seed that gives another key signs nothing", async () => {
    const key = await generateSliceWalletSessionKey()
    const other = await generateSliceWalletSessionKey()
    const privateKey = new Uint8Array(key.privateKey)
    privateKey.set(other.privateKey.subarray(32), 32)
    const service = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      limits,
      parent,
      privateKey
    })
    await expect(
      service.signTypedData(grantOf(service.account))
    ).rejects.toThrow()
  })

  test("parses only its exact creation and shape", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      limits,
      parent,
      privateKey: key.privateKey
    })
    const wrapped = await service.signTypedData(grantOf(service.account))
    // Other limits make another account.
    expect(
      parseSliceWalletServiceAccountSignature({
        account: service.account,
        limits: { ...limits, maxRemainingDelegations: 0 },
        signature: wrapped
      })
    ).toBeNull()
    // A wrapper for another address.
    expect(
      parseSliceWalletServiceAccountSignature({
        account: parent,
        limits,
        signature: wrapped
      })
    ).toBeNull()
    // Another key's approval in this account's creation.
    const other = await generateSliceWalletSessionKey()
    const impostor = createSliceWalletServiceAccount({
      account: service.account,
      audienceScopes,
      chainId,
      limits,
      privateKey: other.privateKey
    })
    const foreign = await impostor.signTypedData(grantOf(service.account))
    const { creation } = service
    if (creation === null) throw new Error("A creation key.")
    const { serializeErc6492Signature } = await import("viem")
    expect(
      parseSliceWalletServiceAccountSignature({
        account: service.account,
        limits,
        signature: serializeErc6492Signature({
          address: creation.factory,
          data: creation.factoryData,
          signature: foreign
        })
      })
    ).toBeNull()
    // A permission's signature, and bytes that are none.
    expect(
      parseSliceWalletServiceAccountSignature({
        account: service.account,
        limits,
        signature: concat(["0x02", service.root.id, slice(foreign, 1)])
      })
    ).toBeNull()
    expect(
      parseSliceWalletServiceAccountSignature({
        account: service.account,
        limits,
        signature: "0x00"
      })
    ).toBeNull()
  })

  test("is replaced or retired by its parent through its link, deployed first without code", async () => {
    const key = await generateSliceWalletSessionKey()
    const next = await generateSliceWalletSessionKey()
    const service = getSliceWalletServiceAccount({
      audienceScopes,
      limits,
      parent,
      signer: key.publicKey
    })
    const nextRoot = getSliceWalletGrantRoot({
      audienceScopes,
      limits,
      signer: next.publicKey
    })
    expect(nextRoot.id).not.toBe(service.root.id)
    const setRootAbi = parseAbi([
      "function setRoot((uint256 moduleType, address module, bytes moduleData, bytes internalData)[] packages, bool replace, bytes data)"
    ])
    const readSetRoot = (call: { data: `0x${string}`; to: Address }) => {
      expect(call.to).toBe(addresses.parentExecutor)
      const executed = decodeFunctionData({
        abi: parentExecutorAbi,
        data: call.data
      })
      if (executed.functionName !== "execute") throw new Error("execute")
      const [target, mode, execution] = executed.args
      expect(target).toBe(service.account)
      expect(mode).toBe(kernelSingleExecutionMode)
      expect(getAddress(slice(execution, 0, 20))).toBe(service.account)
      expect(BigInt(slice(execution, 20, 52))).toBe(0n)
      const { args } = decodeFunctionData({
        abi: setRootAbi,
        data: slice(execution, 52)
      })
      return args
    }
    const id = pad(service.root.id, { dir: "right", size: 32 })
    const uninstall = encodeAbiParameters([{ type: "bytes[]" }], [[id, id]])

    const [deploy, replace] = getSliceWalletServiceAccountReplacementCalls({
      account: service.account,
      creation: service,
      currentPermissionId: service.root.id,
      next: nextRoot
    })
    expect(deploy).toEqual({
      data: service.factoryData,
      to: service.factory,
      value: 0n
    })
    if (replace === undefined) throw new Error("The replacement.")
    expect(readSetRoot(replace)).toEqual([nextRoot.installs, true, uninstall])

    const retire = getSliceWalletServiceAccountReplacementCalls({
      account: service.account,
      currentPermissionId: service.root.id,
      next: "retired"
    })
    expect(retire).toHaveLength(1)
    const [packages, replaced, data] = readSetRoot(
      retire[0] ?? { data: "0x", to: parent }
    )
    expect(replaced).toBe(true)
    expect(data).toBe(uninstall)
    expect(packages).toHaveLength(1)
    expect(packages[0]?.module).toBe(addresses.rootValidator)
    expect(packages[0]?.moduleType).toBe(kernelModuleType.validator)
    expect(
      readSliceWalletRootInstallData(packages[0]?.moduleData ?? "0x")
    ).toEqual({
      owners: [
        getSliceWalletSignerId(
          encodeSliceWalletSessionSigner(sliceWalletRetiredServiceAccountKey)
        )
      ],
      salt: zeroHash
    })
  })
})
