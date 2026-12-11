import type { Address } from "viem"
import { getSliceWalletChainPolicy } from "./chains"
import type { SliceWalletLoggingContractDeployment } from "./types/chains"

const addressesOf = ({
  address,
  superseded
}: SliceWalletLoggingContractDeployment) => [
  address,
  ...superseded.map((earlier) => earlier.address)
]

/**
 * Slice's modules that give an account's authority to another key or
 * account, which Slice ID never installs on a person's account and an
 * account change may uninstall on `chainId`: ParentExecutor (a parent
 * account's link, an executor), GrantSignaturePolicy (a permission that
 * signs ERC-8395 grants) and DomainSignaturePolicy (a permission that signs
 * messages of chosen EIP-712 domains), each at its address there and every
 * earlier one. Empty on a chain Slice's wallet doesn't serve.
 */
export const getSliceWalletEvictableModules = (
  chainId: number
): {
  domainSignaturePolicies: readonly Address[]
  executors: readonly Address[]
  grantSignaturePolicies: readonly Address[]
} => {
  let contracts: ReturnType<typeof getSliceWalletChainPolicy>["contracts"]
  try {
    contracts = getSliceWalletChainPolicy(chainId).contracts
  } catch {
    return {
      domainSignaturePolicies: [],
      executors: [],
      grantSignaturePolicies: []
    }
  }
  return {
    domainSignaturePolicies: addressesOf(contracts.domainSignaturePolicy),
    executors: addressesOf(contracts.parentExecutor),
    grantSignaturePolicies: addressesOf(contracts.grantSignaturePolicy)
  }
}
