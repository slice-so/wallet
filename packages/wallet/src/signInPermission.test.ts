import { describe, expect, test } from "bun:test"
import { erc6492BootstrapFactoryAbi } from "@slicekit/abi/wallet"
import {
  concat,
  decodeAbiParameters,
  decodeFunctionData,
  encodeFunctionData,
  type Hex,
  hashTypedData,
  keccak256,
  pad,
  parseErc6492Signature,
  slice,
  stringToHex
} from "viem"
import { sliceWalletKernelAddresses } from "./protocol/constants"
import {
  kernelApprovedInstallAbi,
  kernelFactoryAbi
} from "./protocol/kernel/abi"
import { kernelModuleType } from "./protocol/kernel/constants"
import { resolveSliceWalletDeploymentProfile } from "./protocol/kernel/deploymentProfiles"
import {
  getKernelTypedDataSignHash,
  readKernelTypedDataSignTail
} from "./protocol/kernel/typedDataSign"
import {
  encodeSliceWalletSessionSigner,
  generateSliceWalletSessionKey,
  verifySliceWalletSessionSignature
} from "./protocol/sessionKey"
import { withUndeployedSliceFactories } from "./protocol/test/undeployedSliceFactories"
import { readSliceWalletKeyApproval } from "./protocol/weightedApproval"
import {
  buildSliceWalletSignInPermissionInstallTypedData,
  createSliceWalletSignInPermissionSigner,
  getSliceWalletSignInPermission,
  getSliceWalletSignInPermissionPreparation,
  parseSliceWalletSignInPermissionSignature
} from "./signInPermission"
import {
  createRecordingLeanSphincsRunner,
  rehearsalLeanSphincsVerifier
} from "./test/leanSphincsRunner"
import {
  account,
  approval,
  audienceScopes,
  chainId,
  creation,
  grant,
  limits,
  signerFor,
  validUntil
} from "./test/signInPermission"

const { addresses } = resolveSliceWalletDeploymentProfile()
const hashText = (value: string) => keccak256(stringToHex(value))

const policyParameters = [
  { name: "validUntil", type: "uint48" },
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
    name: "limits",
    type: "tuple"
  }
] as const

describe("an app's sign-in permission", () => {
  test("is GrantSignaturePolicy with its lists, limits and expiry, then WeightedSigner with the key, at its own install nonce", async () => {
    const key = await generateSliceWalletSessionKey()
    const permission = getSliceWalletSignInPermission({
      audienceScopes,
      limits,
      signer: key.publicKey,
      validUntil
    })
    const [policy, signer] = permission.installs
    if (policy === undefined || signer === undefined)
      throw new Error("Two packages.")
    expect(permission.installs).toHaveLength(2)
    expect(policy.moduleType).toBe(kernelModuleType.policy)
    expect(policy.module).toBe(addresses.grantSignaturePolicy)
    expect(signer.moduleType).toBe(kernelModuleType.signer)
    expect(signer.module).toBe(addresses.weightedSigner)
    const policyData = slice(policy.moduleData, 32)
    expect(slice(policy.moduleData, 0, 32)).toBe(
      pad(permission.id, { dir: "right", size: 32 })
    )
    expect(decodeAbiParameters(policyParameters, policyData)).toEqual([
      validUntil,
      {
        anyAudience: false,
        anyScope: false,
        audiences: [hashText("https://api.app.example")],
        maxRemainingDelegations: 0,
        maxRequestValiditySeconds: 60,
        maxSessionSeconds: 7n * 86_400n,
        scopes: [hashText("base"), hashText("orders:write")].sort()
      }
    ])
    const signerData = slice(signer.moduleData, 32)
    expect(permission.id).toBe(
      slice(keccak256(concat([policyData, signerData])), 0, 4)
    )
    expect(permission.configurationHash).toBe(keccak256(signerData))
    // `0x05`, 19 zero bytes and the id, at sequence 0.
    expect(permission.installNonce).toBe(
      BigInt(concat(["0x05", pad("0x", { size: 19 }), permission.id])) << 64n
    )
    // Another expiry is another permission.
    expect(
      getSliceWalletSignInPermission({
        audienceScopes,
        limits,
        signer: key.publicKey,
        validUntil: validUntil + 1
      }).id
    ).not.toBe(permission.id)

    const typedData = buildSliceWalletSignInPermissionInstallTypedData({
      account,
      chainId,
      permission
    })
    expect(typedData.primaryType).toBe("InstallPackages")
    expect(typedData.domain).toMatchObject({
      chainId,
      verifyingContract: account
    })
    expect(typedData.message).toEqual({
      nonce: permission.installNonce,
      packages: permission.installs
    })
  })

  test("its preparation creates the account, then hands Kernel the root's approval of its install", async () => {
    const { key, preparation, signer } = await signerFor()
    expect(preparation.address).toBe(
      sliceWalletKernelAddresses.erc6492BootstrapFactory
    )
    const { args, functionName } = decodeFunctionData({
      abi: erc6492BootstrapFactoryAbi,
      data: preparation.data
    })
    expect(functionName).toBe("deployAndCall")
    const [packages, index, call] = args as readonly [unknown, bigint, Hex]
    const deploy = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: creation.factoryData
    })
    expect([packages, index]).toEqual([...deploy.args])
    expect(
      decodeFunctionData({ abi: kernelApprovedInstallAbi, data: call }).args
    ).toEqual([
      false,
      signer.permission.installNonce,
      signer.permission.installs,
      approval
    ])
    expect(signer.signer).toBe(key.publicKey)
  })

  test("its preparation is refused where Slice's bootstrap factory isn't deployed, and for a creation that isn't KernelFactory's deploy", async () => {
    const { signer } = await signerFor()
    const preparing = (chain: number, factoryData: Hex) => () =>
      getSliceWalletSignInPermissionPreparation({
        approval,
        chainId: chain,
        creation: { factoryData },
        permission: signer.permission
      })
    expect(preparing(8453, creation.factoryData)().address).toBe(
      sliceWalletKernelAddresses.erc6492BootstrapFactory
    )
    await withUndeployedSliceFactories(8453, () =>
      expect(preparing(8453, creation.factoryData)).toThrow(
        "bootstrap factory isn't on this chain"
      )
    )
    const deploy = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: creation.factoryData
    })
    expect(
      preparing(
        chainId,
        encodeFunctionData({
          abi: kernelFactoryAbi,
          args: deploy.args,
          functionName: "getAddress"
        })
      )
    ).toThrow("An account's creation is KernelFactory's deploy.")
  })

  test("signs a grant as the account through the permission: in the preparation's wrapper until installed, bare after", async () => {
    const { key, preparation, signer } = await signerFor()
    const wrapped = await signer.signTypedData(grant)
    const bare = await signer.signTypedData(grant, { installed: true })
    expect(parseErc6492Signature(wrapped)).toEqual({
      address: preparation.address,
      data: preparation.data,
      signature: bare
    })

    // A permission's type and id, the policy's slot and the key's approval,
    // then the tail.
    const read = readKernelTypedDataSignTail(bare)
    if (read === null) throw new Error("No TypedDataSign tail.")
    expect(slice(read.signature, 0, 5)).toBe(
      concat(["0x02", signer.permission.id])
    )
    const [[slot, keyApproval]] = decodeAbiParameters(
      [{ type: "bytes[]" }],
      slice(read.signature, 5)
    )
    if (slot === undefined || keyApproval === undefined)
      throw new Error("Two signatures.")
    expect(
      decodeAbiParameters(
        [
          { type: "bytes32" },
          { type: "bool" },
          { type: "bytes32[11]" },
          { type: "bytes32[]" }
        ],
        slot
      )[3]
    ).toEqual([
      hashText("https://api.app.example"),
      pad("0x01"),
      hashText("orders:write")
    ])
    const { signature, signer: named } = readSliceWalletKeyApproval(keyApproval)
    expect(named).toBe(key.publicKey)
    const approvalHash = hashTypedData({
      domain: {
        name: "WeightedSigner",
        verifyingContract: addresses.weightedSigner,
        version: "0.0.1"
      },
      message: {
        configurationHash: signer.permission.configurationHash,
        hash: getKernelTypedDataSignHash({ account, chainId, ...read }),
        id: pad(signer.permission.id, { dir: "right", size: 32 })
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

  test("signs, and names its key, under the verifier the key was made under, whichever is current", async () => {
    const key = await generateSliceWalletSessionKey()
    const signer = encodeSliceWalletSessionSigner(
      slice(key.publicKey, 20),
      rehearsalLeanSphincsVerifier
    )
    const permission = getSliceWalletSignInPermission({
      audienceScopes,
      limits,
      signer,
      validUntil
    })
    const { runner, signedUnder } = await createRecordingLeanSphincsRunner()
    const made = createSliceWalletSignInPermissionSigner({
      account,
      audienceScopes,
      chainId,
      leanSphincs: { runner },
      limits,
      preparation: getSliceWalletSignInPermissionPreparation({
        approval,
        chainId,
        creation,
        permission
      }),
      privateKey: key.privateKey,
      validUntil,
      verifier: rehearsalLeanSphincsVerifier
    })
    expect(made.signer).toBe(signer)
    expect(made.permission).toEqual(permission)
    expect(made.permission.id).not.toBe(
      getSliceWalletSignInPermission({
        audienceScopes,
        limits,
        signer: key.publicKey,
        validUntil
      }).id
    )
    const read = parseSliceWalletSignInPermissionSignature({
      account,
      signature: await made.signTypedData(grant)
    })
    expect(signedUnder).toEqual([rehearsalLeanSphincsVerifier])
    expect(read?.signer).toBe(signer)
    expect(read?.permissionId).toBe(permission.id)
  })

  test("signs only ERC-8395 grants", async () => {
    const { signer } = await signerFor()
    await expect(
      signer.signTypedData({
        domain: grant.domain,
        message: { contents: "hello" },
        primaryType: "Mail",
        types: { Mail: [{ name: "contents", type: "string" }] }
      })
    ).rejects.toThrow("only ERC-8395 grants")
  })
})
