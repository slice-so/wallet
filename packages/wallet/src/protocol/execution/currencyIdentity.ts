import { nativeUsdcDeployments } from "@slicekit/abi/deployments"
import { zeroAddress } from "viem"

// Identity comes from contracts, never a provider's ticker. A local token
// with the same symbol as a stablecoin must not become the default send.
const deployments = new Map<string, { id: string; peg?: "EUR" | "USD" }>([
  // https://developers.circle.com/stablecoins/eurc-contract-addresses
  [
    "1:0x1abaea1f7c830bd89acc67ec4af516284b1bc33c",
    { id: "circle:eurc", peg: "EUR" }
  ],
  [
    "8453:0x60a3e35cc302bfa44cb288bc5a4f316fdb1adb42",
    { id: "circle:eurc", peg: "EUR" }
  ],
  // https://tether.to/en/supported-protocols/
  [
    "1:0xdac17f958d2ee523a2206206994597c13d831ec7",
    { id: "tether:usdt", peg: "USD" }
  ],
  [
    "42161:0xfd086bc7cd5c481dcc9c85ebe478a1c0b69fcbb9",
    { id: "usdt0:usdt0", peg: "USD" }
  ],
  [
    "10:0x94b008aa00579c1307b0ef2c499ad98a8ce58e58",
    { id: "optimism:usdt", peg: "USD" }
  ],
  [
    "1:0x6b175474e89094c44da98b954eedeac495271d0f",
    { id: "maker:dai", peg: "USD" }
  ],
  ["1:0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2", { id: "wrapped:eth" }],
  ["8453:0x4200000000000000000000000000000000000006", { id: "wrapped:eth" }],
  ["10:0x4200000000000000000000000000000000000006", { id: "wrapped:eth" }],
  ["42161:0x82af49447d8a07e3bd95bd0d56f35241523fbab1", { id: "wrapped:eth" }]
])

/** Recognized equivalents across networks, or a chain-specific ERC-20 identity. */
export function getWalletCurrencyIdentity(chainId: number, contract: string) {
  const address = contract.toLowerCase()
  if (address === zeroAddress) return { id: "native:eth", peg: undefined }
  if (address === nativeUsdcDeployments[chainId])
    return { id: "cmc:3408", peg: "USD" as const }
  return (
    deployments.get(`${chainId}:${address}`) ?? {
      id: `eip155:${chainId}:erc20:${address}`,
      peg: undefined
    }
  )
}
