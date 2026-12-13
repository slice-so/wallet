import { describe, expect, test } from "bun:test"
import { slicerRegistryHookAbi } from "@slicekit/abi/wallet"
import { oauthMaximumSlicerIds } from "@slicekit/commerce"
import {
  type Address,
  decodeFunctionData,
  encodeAbiParameters,
  getAddress,
  maxUint256,
  pad,
  toHex,
  zeroAddress
} from "viem"
import { parseSliceWalletPolicyDescriptor } from "./frame/protocol"
import {
  getSliceWalletChainPolicy,
  sliceWalletDevelopmentChainIds,
  sliceWalletSupportedChainIds
} from "./protocol/chains"
import {
  assertSliceStoreManagementPolicyDescriptor,
  createSliceStoreManagementPolicyDescriptor
} from "./protocol/execution/commerce/policies"
import { classifySliceSmartAccountCall } from "./protocol/execution/utils/sliceCallPolicy"
import {
  getWalletPermissionId,
  getWalletPolicyHash,
  normalizeWalletPolicyDescriptor,
  parseSerializedWalletPolicyDescriptor,
  serializeWalletPolicyDescriptor,
  toWalletPermissionHook,
  toWalletPermissionPolicies,
  walletPolicyDescriptorsEqual
} from "./protocol/policy"
import {
  getSliceStoreScopeQuery,
  getSliceStoreScopeUpdateCall,
  resolveSliceStoreScopeMembership,
  sliceStoreManagementInstallBaseGas,
  sliceStoreManagementInstallGasPerStore,
  sliceStoreScopeOperationGasMargin
} from "./protocol/storeScope"

const account = "0x0000000000000000000000000000000000000001" as const
const first = {
  slicerId: 0n,
  address: getAddress("0x00000000000000000000000000000000000000ab")
}
const second = {
  slicerId: maxUint256,
  address: getAddress("0x00000000000000000000000000000000000000ce")
}
const parameters = {
  account,
  chainId: 8453,
  operations: ["removeProduct"],
  startsAt: 1,
  expiresAt: 100
} as const
const broad = createSliceStoreManagementPolicyDescriptor(parameters)
const selected = { ...broad, stores: [second, first] }
const firstOnly = { ...broad, stores: [first] }

describe("store-scoped wallet permissions", () => {
  test("uses the install gas bounds exercised by Kernel", async () => {
    const source = await Bun.file(
      new URL(
        "../../contracts/wallet/test/SlicerRegistryHook/StoreScopeGas.t.sol",
        import.meta.url
      )
    ).text()
    const bounds = Object.fromEntries(
      [...source.matchAll(/uint256 private constant (\w+) = ([0-9_]+);/g)].map(
        ([, name, value]) => [name, BigInt(value.replaceAll("_", ""))]
      )
    )
    expect(bounds.INSTALL_BASE).toBe(sliceStoreManagementInstallBaseGas)
    expect(bounds.INSTALL_PER_STORE).toBe(
      sliceStoreManagementInstallGasPerStore
    )
  })

  test("installs a key with every store an OAuth connection can select in one operation on every chain", () => {
    for (const chainId of [
      ...sliceWalletSupportedChainIds,
      ...sliceWalletDevelopmentChainIds
    ])
      expect(
        sliceStoreManagementInstallBaseGas +
          sliceStoreManagementInstallGasPerStore *
            BigInt(oauthMaximumSlicerIds) +
          sliceStoreScopeOperationGasMargin
      ).toBeLessThanOrEqual(
        getSliceWalletChainPolicy(chainId).executionSafety.maxCallGasLimit
      )
  })

  test("normalizes, serializes and reads ids and addresses together across both protocol parsers", () => {
    const normalized = normalizeWalletPolicyDescriptor(selected)
    expect(normalized.stores).toEqual(
      [first, second].map(({ address, slicerId }) => ({
        address: address.toLowerCase() as Address,
        slicerId
      }))
    )
    const serialized = serializeWalletPolicyDescriptor(selected)
    expect(serialized.stores?.map((store) => store.slicerId)).toEqual([
      "0",
      maxUint256.toString()
    ])
    expect(parseSerializedWalletPolicyDescriptor(serialized)).toEqual(
      normalized
    )
    expect(parseSliceWalletPolicyDescriptor(selected)).toEqual(normalized)
    for (const stores of [
      [{ address: first.address, slicerId: "1.5" }],
      [{ slicerId: "0" }],
      [{ ...first, slicerId: "1", other: true }]
    ])
      expect(() =>
        parseSerializedWalletPolicyDescriptor({ ...serialized, stores })
      ).toThrow()
  })

  test("accepts more than 50 stores and rejects empty, duplicate, invalid or non-management scopes", () => {
    const large = Array.from({ length: 51 }, (_, index) => ({
      slicerId: BigInt(index),
      address: toHex(index + 1, { size: 20 })
    }))
    expect(() =>
      normalizeWalletPolicyDescriptor({ ...broad, stores: large.slice(0, 50) })
    ).not.toThrow()
    expect(
      normalizeWalletPolicyDescriptor({ ...broad, stores: large }).stores
    ).toEqual(large)
    for (const stores of [
      [],
      [first, { ...first, address: second.address }],
      [first, { ...second, address: first.address.toLowerCase() as Address }],
      [{ ...first, address: zeroAddress }],
      [{ ...first, slicerId: -1n }],
      [{ ...second, slicerId: maxUint256 + 1n }]
    ])
      expect(() =>
        normalizeWalletPolicyDescriptor({ ...broad, stores })
      ).toThrow()
    for (const grantKind of ["generic", "checkout"] as const)
      expect(() =>
        normalizeWalletPolicyDescriptor({ ...selected, grantKind })
      ).toThrow()
  })

  test("the id binds scoping, while comparisons and attenuation bind the actual pairs", () => {
    expect(getWalletPolicyHash(broad)).not.toBe(getWalletPolicyHash(firstOnly))
    expect(getWalletPolicyHash(firstOnly)).toBe(getWalletPolicyHash(selected))
    expect(getWalletPermissionId(firstOnly, account)).toBe(
      getWalletPermissionId(selected, account)
    )
    expect(walletPolicyDescriptorsEqual(selected, firstOnly)).toBe(false)
    expect(
      walletPolicyDescriptorsEqual(selected, {
        ...broad,
        stores: [first, second]
      })
    ).toBe(true)
    const swapped = {
      ...broad,
      stores: [
        { ...first, address: second.address },
        { ...second, address: first.address }
      ]
    }
    expect(walletPolicyDescriptorsEqual(selected, swapped)).toBe(false)
    expect(() =>
      assertSliceStoreManagementPolicyDescriptor(swapped, selected)
    ).toThrow()
    expect(() =>
      assertSliceStoreManagementPolicyDescriptor(firstOnly, selected)
    ).not.toThrow()
    expect(() =>
      assertSliceStoreManagementPolicyDescriptor(selected, firstOnly)
    ).toThrow()
    expect(() =>
      assertSliceStoreManagementPolicyDescriptor(selected, broad)
    ).not.toThrow()
    expect(() =>
      assertSliceStoreManagementPolicyDescriptor(broad, selected)
    ).toThrow()
  })

  test("installs only store ids on the registry hook, keeping the call and timestamp policies", () => {
    expect(selected.calls).toEqual(broad.calls)
    const policies = toWalletPermissionPolicies(selected)
    expect(policies.map((item) => item.kind)).toEqual(["call", "timestamp"])
    expect(policies).toEqual(toWalletPermissionPolicies(broad))
    const address =
      getSliceWalletChainPolicy(8453).contracts.slicerRegistryHook.address
    expect(toWalletPermissionHook(broad)).toEqual({ address, data: "0x" })
    expect(toWalletPermissionHook(selected)).toEqual({
      address,
      data: encodeAbiParameters(
        [{ type: "uint256[]" }],
        [[first.slicerId, second.slicerId]]
      )
    })
  })

  test("distinguishes a missing store from an inconsistent registry result", () => {
    const stores = [first, second]
    expect(
      resolveSliceStoreScopeMembership(stores, [first.address, zeroAddress])
    ).toEqual([true, false])
    expect(
      resolveSliceStoreScopeMembership(stores, [second.address, first.address])
    ).toBeUndefined()
    expect(
      resolveSliceStoreScopeMembership(stores, [first.address])
    ).toBeUndefined()
  })

  test("rejects malformed permission ids before building an update", () => {
    for (const permissionId of ["0x1234567", "0x1234567g"] as const) {
      expect(() =>
        getSliceStoreScopeUpdateCall({
          chainId: 8453,
          permissionId,
          add: [first],
          remove: []
        })
      ).toThrow("four bytes")
    }
  })

  test("reads and updates the Kernel hook id and admits the update only with root validation", () => {
    const permissionId = "0x12345678"
    const hookId = pad("0x010212345678", { dir: "right", size: 32 })
    const query = getSliceStoreScopeQuery({
      chainId: 8453,
      account,
      permissionId,
      slicerIds: [first.slicerId, second.slicerId]
    })
    expect(query.args).toEqual([
      hookId,
      account,
      [first.slicerId, second.slicerId]
    ])
    const call = getSliceStoreScopeUpdateCall({
      add: [second],
      remove: [first],
      permissionId,
      chainId: 8453
    })
    expect(call.to).toBe(
      getSliceWalletChainPolicy(8453).contracts.slicerRegistryHook.address
    )
    expect(query.address).toBe(call.to)
    expect(call.value).toBe(0n)
    expect(
      decodeFunctionData({ abi: slicerRegistryHookAbi, data: call.data })
    ).toEqual({
      functionName: "updateStores",
      args: [hookId, [second.slicerId], [first.slicerId]]
    })
    const execution = { target: call.to, data: call.data, value: 0n }
    const context = {
      allowAccountAdministration: true,
      chainId: 8453,
      sender: account
    }
    expect(classifySliceSmartAccountCall(execution, context)).toBe("invalid")
    expect(
      classifySliceSmartAccountCall(execution, {
        ...context,
        isRootValidation: false
      })
    ).toBe("invalid")
    expect(
      classifySliceSmartAccountCall(execution, {
        ...context,
        isRootValidation: true
      })
    ).toBe("account")
    expect(
      classifySliceSmartAccountCall(
        { ...execution, value: 1n },
        { ...context, isRootValidation: true }
      )
    ).toBe("invalid")
  })
})
