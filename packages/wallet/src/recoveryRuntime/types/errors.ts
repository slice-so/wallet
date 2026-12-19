import type { SliceWalletRotationChainOutcome } from "../../types"

/** A chain a recovery step hasn't reached, and why. */
export type SliceWalletRecoveryIncompleteChain = {
  chainId: number
  chainName: string
  error?: string
  status: SliceWalletRotationChainOutcome["status"] | "reverted"
}
