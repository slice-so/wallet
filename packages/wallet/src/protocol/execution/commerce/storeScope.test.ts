import { expect, test } from "bun:test"
import {
  fundsModuleAbi,
  hookAbi,
  productsModuleAbi,
  sliceCoreAbi,
  slicerAbi
} from "@slicekit/abi"
import {
  type AbiFunction,
  concat,
  getAbiItem,
  toFunctionSelector,
  toHex
} from "viem"
import { assertStoreScopeCall } from "../../storeScope"
import {
  createSliceStoreManagementPolicyDescriptor,
  sliceStoreManagementOperations
} from "./policies"

// SlicerRegistryHook reads the first word after the selector, the target address,
// or rejects the operation outright. Every new operation needs an explicit choice.
const byId = [
  "addProduct",
  "editProduct",
  "editProductMetadata",
  "removeProduct",
  "setProductType",
  "setProductTypeHooks",
  "setStoreConfig"
] as const

test("every management operation has a known store location in the generated ABI", () => {
  type Operation = (typeof sliceStoreManagementOperations)[number]
  const checked: Operation[] = []
  const store = { slicerId: 7n, address: toHex(1, { size: 20 }) }
  const other = toHex(2, { size: 20 })
  const checkLocation = (
    operation: Operation,
    item: AbiFunction,
    location: "id" | "address" | "unscoped"
  ) => {
    const { calls } = createSliceStoreManagementPolicyDescriptor({
      account: other,
      chainId: 8453,
      startsAt: 1_900_000_000,
      expiresAt: 2_000_000_000,
      operations: [operation]
    })
    const selector = toFunctionSelector(item)
    expect([...new Set(calls.map((call) => call.selector))]).toEqual([selector])
    const check = (to: typeof other, id: bigint) => () =>
      assertStoreScopeCall(
        { to, data: concat([selector, toHex(id, { size: 32 })]) },
        [store]
      )
    if (location === "id") expect(check(other, store.slicerId)).not.toThrow()
    else expect(check(other, store.slicerId)).toThrow("store scope")
    if (location === "address") expect(check(store.address, 0n)).not.toThrow()
    else expect(check(store.address, 0n)).toThrow("store scope")
    if (location === "unscoped")
      expect(check(store.address, store.slicerId)).toThrow("store scope")
    checked.push(operation)
  }
  const slicerId = { name: "slicerId", type: "uint256" }
  for (const name of byId) {
    const item = productsModuleAbi.find(
      (entry) => entry.type === "function" && entry.name === name
    )
    if (item?.type !== "function")
      throw new Error(`Missing ABI function ${name}`)
    expect(item.inputs[0]).toMatchObject(slicerId)
    checkLocation(name, item, "id")
  }
  const configure = getAbiItem({ abi: hookAbi, name: "configure" })
  const target = configure.inputs[0]
  // A dynamic tuple would put an offset in the first word.
  expect(target.type).toBe("tuple")
  expect(target.components[0]).toMatchObject(slicerId)
  expect(target.components.map(({ type }) => type)).toEqual([
    "uint256",
    "uint8",
    "uint32",
    "uint32"
  ])
  checkLocation("configureProduct", configure, "id")

  for (const name of ["release", "_addCurrencies"] as const)
    checkLocation(name, getAbiItem({ abi: slicerAbi, name }), "address")
  checkLocation(
    "slice",
    getAbiItem({ abi: sliceCoreAbi, name: "slice" }),
    "unscoped"
  )
  checkLocation(
    "batchWithdraw",
    getAbiItem({ abi: fundsModuleAbi, name: "batchWithdraw" }),
    "unscoped"
  )
  expect(checked.sort()).toEqual([...sliceStoreManagementOperations].sort())
})
