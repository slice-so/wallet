import { slicerRegistryHookAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  encodeAbiParameters,
  encodeFunctionData,
  getAbiItem,
  type Hex,
  isAddress,
  isAddressEqual,
  maxUint256,
  zeroAddress
} from "viem"
import { getSliceWalletChainPolicy } from "./chains"
import {
  addCurrenciesSelector,
  batchWithdrawSelector,
  releaseSelector,
  sliceSelector
} from "./execution/commerce/storeSelectors"
import { getKernelPermissionHookId } from "./kernel/permission"
import type { WalletCall, WalletPolicyDescriptor } from "./types/policy"

type Stores = NonNullable<WalletPolicyDescriptor["stores"]>

// The Kernel install and update gas bounds are checked by StoreScopeGas.t.sol.
export const sliceStoreManagementInstallBaseGas = 1_750_000n
export const sliceStoreManagementInstallGasPerStore = 23_000n
export const sliceStoreScopeUpdateBaseGas = 50_000n
export const sliceStoreScopeUpdateGasPerStore = 24_000n
export const sliceStoreScopeOperationGasMargin = 100_000n

export const getSliceStoreScopeInstallCapacity = (chainId: number) => {
  const available =
    getSliceWalletChainPolicy(chainId).executionSafety.maxCallGasLimit -
    sliceStoreScopeOperationGasMargin -
    sliceStoreManagementInstallBaseGas
  return Math.max(0, Number(available / sliceStoreManagementInstallGasPerStore))
}

export const normalizeStoreScope = (stores: Stores) => {
  if (stores.length === 0)
    throw new Error("A store scope must contain at least one store.")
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

const scopeIds = (stores: Stores) => stores.map(({ slicerId }) => slicerId)

const updateStores = getAbiItem({
  abi: slicerRegistryHookAbi,
  name: "updateStores"
})
export const encodeStoreScope = (stores: Stores) =>
  encodeAbiParameters([updateStores.inputs[1]], [scopeIds(stores)])

/** Read the registered address of each selected store at the same block as membership. */
export const getSliceStoreScopeQuery = ({
  chainId,
  permissionId,
  account,
  slicerIds
}: {
  chainId: number
  permissionId: Hex
  account: Address
  slicerIds: readonly bigint[]
}) =>
  ({
    abi: slicerRegistryHookAbi,
    address:
      getSliceWalletChainPolicy(chainId).contracts.slicerRegistryHook.address,
    functionName: "storesInScope",
    args: [getKernelPermissionHookId(permissionId), account, slicerIds]
  }) as const

/** Zero marks an absent store. A different registered address invalidates the whole result. */
export const resolveSliceStoreScopeMembership = (
  stores: readonly { address: Address }[],
  addresses: readonly Address[]
) => {
  if (addresses.length !== stores.length) return undefined
  const held: boolean[] = []
  for (const [i, address] of addresses.entries()) {
    const selected = !isAddressEqual(address, zeroAddress)
    if (selected && !isAddressEqual(address, stores[i].address))
      return undefined
    held.push(selected)
  }
  return held
}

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
  return {
    to: getSliceWalletChainPolicy(chainId).contracts.slicerRegistryHook.address,
    value: 0n,
    data: encodeFunctionData({
      abi: slicerRegistryHookAbi,
      functionName: "updateStores",
      args: [
        getKernelPermissionHookId(permissionId),
        scopeIds(add),
        scopeIds(remove)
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
