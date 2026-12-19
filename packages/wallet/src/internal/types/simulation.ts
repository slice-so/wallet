import type { Address } from "viem"

export type SliceWalletSnapshotMetadata = {
  address: Address
  decimals: number | null
  symbol: string | null
}

export type SliceWalletSnapshotValues = {
  allowances: Map<string, bigint>
  entryPointDeposit: bigint
  metadata: Map<string, SliceWalletSnapshotMetadata>
  nativeBalance: bigint
  /** One ERC-721 token's approved address, the zero address for none. */
  nftTokenApprovals: Map<string, Address>
  /** Permit2's allowance: its amount and when it ends (Unix seconds). */
  permit2Allowances: Map<string, { amount: bigint; expiration: number }>
  tokenBalances: Map<string, bigint>
}
