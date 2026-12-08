import { describe, expect, test } from "bun:test"
import {
  bytesToHex,
  concat,
  decodeFunctionData,
  hashTypedData,
  keccak256,
  slice,
  zeroHash
} from "viem"
import { anvil } from "viem/chains"
import { kernelFactoryAbi } from "./protocol/kernel/abi"
import { resolveSliceWalletDeployment } from "./protocol/kernel/deploymentProfiles"
import { predictKernelAddress } from "./protocol/kernel/factory"
import {
  getKernelTypedDataSignHash,
  readKernelTypedDataSignTail
} from "./protocol/kernel/typedDataSign"
import { getSliceWalletSignerId } from "./protocol/ownerKey"
import {
  generateSliceWalletSessionKey,
  verifySliceWalletSessionSignature
} from "./protocol/sessionKey"
import { readSliceWalletKeyApproval } from "./protocol/weightedApproval"
import {
  encodeSliceWalletRootMessageApproval,
  getSliceWalletRootMessageApprovalHash,
  readSliceWalletRootInstallData
} from "./protocol/weightedRoot"
import { parseSliceWalletAccountSignature } from "./server"
import {
  createSliceWalletServiceAccount,
  getSliceWalletServiceAccount
} from "./serviceAccount"

const chainId = anvil.id
const deployment = resolveSliceWalletDeployment({ chainId })

const grant = {
  domain: {
    chainId: 1,
    name: "Example",
    verifyingContract: "0x0000000000000000000000000000000000000e7a",
    version: "1"
  },
  message: { audience: "https://api.example", expiresAt: 1_800_000_000n },
  primaryType: "Grant",
  types: {
    Grant: [
      { name: "audience", type: "string" },
      { name: "expiresAt", type: "uint64" }
    ]
  }
} as const

describe("a service account", () => {
  test("is KernelFactory's account of a root whose one owner is its key", async () => {
    const key = await generateSliceWalletSessionKey()
    const publicKey = bytesToHex(key.privateKey.subarray(32))
    const service = getSliceWalletServiceAccount({ chainId, publicKey })
    expect(service.signer).toBe(key.publicKey)
    expect(service.factory).toBe(deployment.factory)

    const { args, functionName } = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: service.factoryData
    })
    expect(functionName).toBe("deploy")
    if (functionName !== "deploy") throw new Error("Not a deploy call.")
    const [packages, nonce] = args
    expect(nonce).toBe(0n)
    expect(packages).toHaveLength(1)
    expect(packages[0]?.module).toBe(deployment.rootValidator)
    const moduleData = packages[0]?.moduleData ?? "0x"
    expect(readSliceWalletRootInstallData(moduleData)).toEqual({
      owners: [getSliceWalletSignerId(key.publicKey)],
      salt: zeroHash
    })
    expect(service.installHash).toBe(keccak256(moduleData))
    expect(service.account).toBe(
      predictKernelAddress({
        factory: deployment.factory,
        implementation: deployment.implementation,
        nonce: 0n,
        packages
      })
    )

    const other = await generateSliceWalletSessionKey()
    expect(
      getSliceWalletServiceAccount({
        chainId,
        publicKey: bytesToHex(other.privateKey.subarray(32))
      }).account
    ).not.toBe(service.account)
  })

  test("signs typed data as its root checks it, in ERC-6492 that only creates it", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      chainId,
      privateKey: key.privateKey
    })
    const wrapped = await service.signTypedData(grant)
    const signature = parseSliceWalletAccountSignature({
      account: service.account,
      signature: wrapped
    })
    if (signature === null) throw new Error("The wrapper was refused.")

    const read = readKernelTypedDataSignTail(signature)
    if (read === null) throw new Error("No TypedDataSign tail.")
    const { signature: rootSignature, ...tail } = read
    expect(
      keccak256(concat(["0x1901", tail.appDomainSeparator, tail.contents]))
    ).toBe(hashTypedData(grant))
    expect(slice(rootSignature, 0, 1)).toBe("0x00")

    const approval = readSliceWalletKeyApproval(slice(rootSignature, 1))
    expect(approval.signer).toBe(service.signer)
    const approvalHash = getSliceWalletRootMessageApprovalHash({
      hash: getKernelTypedDataSignHash({
        account: service.account,
        chainId,
        ...tail
      }),
      installHash: service.installHash,
      validator: deployment.rootValidator
    })
    expect(
      keccak256(
        encodeSliceWalletRootMessageApproval({
          hash: getKernelTypedDataSignHash({
            account: service.account,
            chainId,
            ...tail
          }),
          installHash: service.installHash,
          validator: deployment.rootValidator
        })
      )
    ).toBe(approvalHash)
    expect(
      verifySliceWalletSessionSignature({
        hash: approvalHash,
        signature: approval.signature,
        signer: service.signer
      })
    ).toBe(true)
    // Another account's approval it is not.
    expect(
      verifySliceWalletSessionSignature({
        hash: getSliceWalletRootMessageApprovalHash({
          hash: getKernelTypedDataSignHash({
            account: service.account,
            chainId,
            ...tail
          }),
          installHash: zeroHash,
          validator: deployment.rootValidator
        }),
        signature: approval.signature,
        signer: service.signer
      })
    ).toBe(false)
  })

  test("a seed that gives another key signs nothing", async () => {
    const key = await generateSliceWalletSessionKey()
    const other = await generateSliceWalletSessionKey()
    const privateKey = new Uint8Array(key.privateKey)
    privateKey.set(other.privateKey.subarray(32), 32)
    const service = createSliceWalletServiceAccount({ chainId, privateKey })
    await expect(service.signTypedData(grant)).rejects.toThrow()
  })
})
