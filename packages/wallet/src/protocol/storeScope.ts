import { storeScopePolicyAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  encodeAbiParameters,
  encodeFunctionData,
  getAbiItem,
  type Hex,
  isAddress,
  isAddressEqual,
  maxUint256,
  pad,
  zeroAddress
} from "viem"
import { getSliceWalletChainPolicy } from "./chains"
import {
  addCurrenciesSelector,
  batchWithdrawSelector,
  releaseSelector,
  sliceSelector
} from "./execution/commerce/storeSelectors"
import type { WalletCall, WalletPolicyDescriptor } from "./types/policy"

type Stores = NonNullable<WalletPolicyDescriptor["stores"]>

export const maximumSliceStoreScopeStores = 50

// The Kernel install and update gas bounds are checked by StoreScopePolicyGas.t.sol.
export const sliceStoreManagementInstallBaseGas = 1_800_000n
export const sliceStoreManagementInstallGasPerStore = 47_000n
export const sliceStoreScopeUpdateBaseGas = 50_000n
export const sliceStoreScopeUpdateGasPerStore = 47_000n
export const sliceStoreScopeOperationGasMargin = 100_000n

export const getSliceStoreScopeInstallCapacity = (chainId: number) => {
  const available =
    getSliceWalletChainPolicy(chainId).executionSafety.maxCallGasLimit -
    sliceStoreScopeOperationGasMargin -
    sliceStoreManagementInstallBaseGas
  return Math.max(
    0,
    Math.min(
      maximumSliceStoreScopeStores,
      Number(available / sliceStoreManagementInstallGasPerStore)
    )
  )
}

export const normalizeStoreScope = (stores: Stores) => {
  if (stores.length === 0 || stores.length > maximumSliceStoreScopeStores)
    throw new Error("A store scope must contain between 1 and 50 stores.")
  const ids = new Set<bigint>()
  const addresses = new Set<Address>()
  const normalized = stores.map(({ address, slicerId }) => {
    if (
      typeof slicerId !== "bigint" ||
      slicerId < 0n ||
      slicerId > maxUint256 ||
      !isAddress(address, { strict: false }) ||
      isAddressEqual(address, zeroAddress)
    )
      throw new Error("Invalid store scope id or address.")
    const lower = address.toLowerCase() as Address
    if (ids.has(slicerId) || addresses.has(lower))
      throw new Error("A store scope contains duplicate ids or addresses.")
    ids.add(slicerId)
    addresses.add(lower)
    return { address: lower, slicerId }
  })
  return normalized.sort((a, b) =>
    a.slicerId < b.slicerId ? -1 : a.slicerId > b.slicerId ? 1 : 0
  )
}

const scopeTuples = (stores: Stores) =>
  stores.map(({ address, slicerId }) => ({ store: address, slicerId }))

const updateStores = getAbiItem({
  abi: storeScopePolicyAbi,
  name: "updateStores"
})
export const encodeStoreScope = (stores: Stores) =>
  encodeAbiParameters([updateStores.inputs[1]], [scopeTuples(stores)])

export const getSliceStoreScopeUpdateCall = ({
  chainId,
  permissionId,
  add,
  remove
}: {
  chainId: number
  permissionId: Hex
  add: Stores
  remove: Stores
}) => {
  if (!/^0x[0-9a-f]{8}$/i.test(permissionId))
    throw new Error("Kernel permission id must be four bytes.")
  return {
    to: getSliceWalletChainPolicy(chainId).contracts.storeScopePolicy.address,
    value: 0n,
    data: encodeFunctionData({
      abi: storeScopePolicyAbi,
      functionName: "updateStores",
      args: [
        pad(permissionId, { dir: "right", size: 32 }),
        scopeTuples(add),
        scopeTuples(remove)
      ]
    })
  }
}

export const assertStoreScopeCall = (call: WalletCall, stores: Stores) => {
  const data = call.data ?? "0x"
  const selector = data.slice(0, 10).toLowerCase()
  if (selector === releaseSelector || selector === addCurrenciesSelector) {
    if (stores.some((store) => isAddressEqual(call.to, store.address))) return
  } else if (
    selector !== sliceSelector &&
    selector !== batchWithdrawSelector &&
    data.length >= 74
  ) {
    const id = BigInt(`0x${data.slice(10, 74)}`)
    if (stores.some((store) => store.slicerId === id)) return
  }
  throw new Error("Wallet call is outside the delegated policy’s store scope.")
}
