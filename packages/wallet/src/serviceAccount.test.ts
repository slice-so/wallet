import { describe, expect, test } from "bun:test"
import {
  type Address,
  concat,
  decodeAbiParameters,
  decodeFunctionData,
  hashTypedData,
  keccak256,
  pad,
  slice,
  zeroHash
} from "viem"
import { kernelFactoryAbi } from "./protocol/kernel/abi"
import { kernelModuleType } from "./protocol/kernel/constants"
import { resolveSliceWalletDeploymentProfile } from "./protocol/kernel/deploymentProfiles"
import { predictKernelAddress } from "./protocol/kernel/factory"
import {
  getKernelTypedDataSignHash,
  getKernelTypedDataSignTypeHash,
  readKernelTypedDataSignTail
} from "./protocol/kernel/typedDataSign"
import { sliceWalletLeanSphincsCurrentVerifier } from "./protocol/leanSphincs"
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
import {
  createSliceWalletServiceAccount,
  getSliceWalletServiceAccount,
  parseSliceWalletServiceAccountSignature
} from "./serviceAccount"
import {
  createRecordingLeanSphincsRunner,
  rehearsalLeanSphincsVerifier
} from "./test/leanSphincsRunner"
import {
  serviceAccountAudienceScopes as audienceScopes,
  serviceAccountChainId as chainId,
  grantTypes as delegationTypes,
  grantDomain,
  serviceAccountGrant as grantOf,
  hashGrantText as hashText,
  serviceAccountLimits as limits,
  serviceAccountParent as parent
} from "./test/serviceAccountGrant"

const { addresses } = resolveSliceWalletDeploymentProfile()
const verifier = sliceWalletLeanSphincsCurrentVerifier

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
      privateKey: key.privateKey,
      verifier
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
      privateKey: key.privateKey,
      verifier
    })
    expect(service.account).toBe(account)
    expect(service.creation).toBeNull()
    const signature = await service.signTypedData(grantOf(account))
    expect(
      parseSliceWalletServiceAccountSignature({ account, limits, signature })
    ).toEqual({ creation: null, signature, signer: key.publicKey })
  })

  test("signs, and derives its account, under the verifier its key was made under, whichever is current", async () => {
    const rehearsal = rehearsalLeanSphincsVerifier
    expect(rehearsal).not.toBe(verifier)
    const { runner, signedUnder } = await createRecordingLeanSphincsRunner()
    const key = await generateSliceWalletSessionKey()
    const current = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      limits,
      parent,
      privateKey: key.privateKey,
      verifier
    })
    const service = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      leanSphincs: { runner },
      limits,
      parent,
      privateKey: key.privateKey,
      verifier: rehearsal
    })
    const signer = encodeSliceWalletSessionSigner(
      slice(key.publicKey, 20),
      rehearsal
    )
    expect(service.signer).toBe(signer)
    // The address is the key's under that verifier, as its parent records it.
    expect(service.account).toBe(
      getSliceWalletServiceAccount({ audienceScopes, limits, parent, signer })
        .account
    )
    expect(service.account).not.toBe(current.account)
    const signature = await service.signTypedData(grantOf(service.account), {
      deployed: true
    })
    expect(signedUnder).toEqual([rehearsal])
    expect(
      parseSliceWalletServiceAccountSignature({
        account: service.account,
        limits,
        signature
      })?.signer
    ).toBe(signer)
  })

  test("is refused without an audience, or with a request window under a whole second", async () => {
    const key = await generateSliceWalletSessionKey()
    const account = (lists: typeof audienceScopes, window: number) => () =>
      getSliceWalletServiceAccount({
        audienceScopes: lists,
        limits: { ...limits, maxRequestValiditySeconds: window },
        parent,
        signer: key.publicKey
      })
    expect(account([], 60)).toThrow("names at least one audience")
    for (const window of [0, 0.5])
      expect(account(audienceScopes, window)).toThrow(
        "request window is at least a second"
      )
    expect(account(audienceScopes, 1)).not.toThrow()
  })

  test("signs nothing but an ERC-8395 grant", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      limits,
      parent,
      privateKey: key.privateKey,
      verifier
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
      privateKey,
      verifier
    })
    await expect(
      service.signTypedData(grantOf(service.account))
    ).rejects.toThrow()
  })
})
