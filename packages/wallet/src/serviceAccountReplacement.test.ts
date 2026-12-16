import { describe, expect, test } from "bun:test"
import { parentExecutorAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  concat,
  decodeFunctionData,
  encodeAbiParameters,
  getAddress,
  pad,
  serializeErc6492Signature,
  slice,
  zeroHash
} from "viem"
import { kernelSetRootAbi } from "./protocol/kernel/abi"
import { kernelSingleExecutionMode } from "./protocol/kernel/constants"
import { resolveSliceWalletDeploymentProfile } from "./protocol/kernel/deploymentProfiles"
import { sliceWalletLeanSphincsCurrentVerifier } from "./protocol/leanSphincs"
import { getSliceWalletSignerId } from "./protocol/ownerKey"
import { readSliceWalletRootInstalls } from "./protocol/rootInstalls"
import {
  encodeSliceWalletSessionSigner,
  generateSliceWalletSessionKey
} from "./protocol/sessionKey"
import { readSliceWalletRootInstallData } from "./protocol/weightedRoot"
import {
  createSliceWalletServiceAccount,
  getSliceWalletGrantRoot,
  getSliceWalletServiceAccount,
  getSliceWalletServiceAccountReplacementCalls,
  isSliceWalletRetiredServiceAccountRoot,
  parseSliceWalletServiceAccountSignature,
  sliceWalletRetiredServiceAccountKey
} from "./serviceAccount"
import {
  serviceAccountAudienceScopes as audienceScopes,
  serviceAccountChainId as chainId,
  serviceAccountGrant as grantOf,
  serviceAccountLimits as limits,
  serviceAccountParent as parent
} from "./test/serviceAccountGrant"

const { addresses } = resolveSliceWalletDeploymentProfile()
const verifier = sliceWalletLeanSphincsCurrentVerifier

describe("a service account's signature, read alone", () => {
  test("parses only its exact creation and shape", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      audienceScopes,
      chainId,
      limits,
      parent,
      privateKey: key.privateKey,
      verifier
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
      privateKey: other.privateKey,
      verifier
    })
    const foreign = await impostor.signTypedData(grantOf(service.account))
    const { creation } = service
    if (creation === null) throw new Error("A creation key.")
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
})

describe("replacing a service account", () => {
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
        abi: kernelSetRootAbi,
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
    const root = readSliceWalletRootInstalls(packages)
    expect(root?.initConfig).toEqual([])
    expect(root?.rootValidator).toBe(addresses.rootValidator)
    expect(readSliceWalletRootInstallData(root?.rootData ?? "0x")).toEqual({
      owners: [
        getSliceWalletSignerId(
          encodeSliceWalletSessionSigner(sliceWalletRetiredServiceAccountKey)
        )
      ],
      salt: zeroHash
    })
  })

  test("tells a retired root by its one owner, the retired key", async () => {
    // The owner the retirement above installs.
    const retired = getSliceWalletSignerId(
      encodeSliceWalletSessionSigner(sliceWalletRetiredServiceAccountKey)
    )
    expect(isSliceWalletRetiredServiceAccountRoot([retired])).toBe(true)
    expect(
      isSliceWalletRetiredServiceAccountRoot([retired.toLowerCase() as Address])
    ).toBe(true)
    const key = await generateSliceWalletSessionKey()
    const live = getSliceWalletSignerId(key.publicKey)
    expect(isSliceWalletRetiredServiceAccountRoot([live])).toBe(false)
    expect(isSliceWalletRetiredServiceAccountRoot([retired, live])).toBe(false)
    expect(isSliceWalletRetiredServiceAccountRoot([])).toBe(false)
  })
})
