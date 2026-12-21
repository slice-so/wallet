import type { Address, Hex } from "viem"
import type { WalletCall } from "../protocol/policy"

export type SliceWalletSimulationAsset =
  | {
      decimals: 18
      symbol: "ETH"
      type: "native"
    }
  | {
      address: Address
      decimals: number | null
      symbol: string | null
      type: "erc20"
    }

export type SliceWalletBalanceDelta = {
  asset: SliceWalletSimulationAsset
  /** Signed execution delta in base units, excluding EntryPoint gas accounting. */
  amount: string
}

export type SliceWalletOutgoingTransfer = {
  /** Positive gross amount emitted by native tracing or an ERC-20 Transfer log. */
  amount: string
  asset: { type: "native" } | { address: Address; type: "erc20" }
  recipient: Address
}

export type SliceWalletAllowanceDelta = {
  asset: Extract<SliceWalletSimulationAsset, { type: "erc20" }>
  /** Signed base-unit delta. */
  amount: string
  /** Exact base-unit allowance at the simulated block boundary. */
  current: string
  /** Replaced grants summed up to the allowance maximum, at least the largest logged limit. Present only above the final limit. */
  peak?: string
  spender: Address
  /** Exact base-unit allowance after the simulated calls. */
  simulated: string
  /**
   * Set for Permit2's allowance, through which the spender takes the token:
   * when it ends (Unix seconds) before and after the calls.
   */
  permit2?: { currentExpiration: string; simulatedExpiration: string }
}

export type SliceWalletUnresolvedAssetChange = {
  address: Address
  kind: "allowance" | "balance"
}

export type SliceWalletNftTransfer = {
  /** Exact ERC-1155 quantity, or 1 for ERC-721. */
  amount: string
  collection: Address
  direction: "in" | "out" | "self"
  from: Address
  standard: "erc721" | "erc1155"
  to: Address
  tokenId: string
}

export type SliceWalletNftApprovalChange = {
  approved: boolean
  grantedThenRevoked?: true
  collection: Address
  operator: Address
}

/** The address one ERC-721 token's approval names, before and after. */
export type SliceWalletNftTokenApprovalChange = {
  collection: Address
  /** Null when no address was approved. */
  current: Address | null
  /** Null when the calls leave no address approved. */
  simulated: Address | null
  temporarySpenders?: readonly Address[]
  tokenId: string
}

export type SliceWalletGasBudgetShortfall = {
  /**
   * Declared per-operation ceilings (preVerification + verification + call)
   * that bundlers and the EntryPoint enforce at inclusion.
   */
  declaredGasCeiling: string
  /** Gas the EntryPoint reported for the whole simulated operation. */
  simulatedGasUsed: string
}

export type SliceWalletExactCallSimulation = {
  account: Address
  allowanceDeltas: readonly SliceWalletAllowanceDelta[]
  balanceDeltas: readonly SliceWalletBalanceDelta[]
  /** Parent-state block used by the simulation. */
  blockNumber: string
  callDataHash: Hex
  calls: readonly WalletCall[]
  /**
   * Non-null when the operation consumed more gas than its declared ceilings
   * allow, which passes simulation but fails inclusion.
   */
  gasBudgetShortfall: SliceWalletGasBudgetShortfall | null
  gasUsed: string
  /** Exact native accounting for a deployed account's EntryPoint operation. */
  nativeAccounting: SliceWalletNativeAccounting | null
  /** Outflows and approvals excluded by review limits. */
  outgoingChangesOmitted?: number
  nftApprovalsOmitted?: number
  nftApprovals: readonly SliceWalletNftApprovalChange[]
  nftTokenApprovals: readonly SliceWalletNftTokenApprovalChange[]
  nftTransfers: readonly SliceWalletNftTransfer[]
  /** Collectible transfers beyond the bounded display set. */
  nftTransfersOmitted: number
  /** Wallet-originated execution transfers, excluding EntryPoint gas funding. */
  outgoingTransfers: readonly SliceWalletOutgoingTransfer[]
  /** Outgoing transfers beyond the bounded observation set. */
  outgoingTransfersOmitted: number
  /** Token-like log emitters whose state could not be measured safely. */
  unresolvedAssetChanges: readonly SliceWalletUnresolvedAssetChange[]
}

export type SliceWalletNativeAccounting = {
  /** Gas charged by EntryPoint for the simulated UserOperation. */
  actualGasCost: string
  entryPointDepositAfter: string
  entryPointDepositBefore: string
  gasPayer: "paymaster" | "wallet"
  walletBalanceAfter: string
  walletBalanceBefore: string
}
