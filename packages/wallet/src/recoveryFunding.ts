import type { Hex } from "viem"
import { estimateFeesPerGas } from "viem/actions"
import { getAction } from "viem/utils"
import { getSliceWalletChainPolicy } from "./protocol/chains"
import { sliceWalletLeanSphincsProfile } from "./protocol/leanSphincs"
import { getSliceWalletRelayL1Gas } from "./relay/batch"
import {
  chargesSliceWalletRelayL1Gas,
  readSliceWalletTransactionOverhead
} from "./relay/dataFee"
import type { SliceWalletPublicClient } from "./types/account"

/** A rotation's calldata before its guardians sign, including their proofs. */
export const recoveryCallBytes = (approvals: number) =>
  1_800 + approvals * (340 + sliceWalletLeanSphincsProfile.signatureBytes)

export class RecoveryBudgetExceededError extends Error {}

export const assertRecoveryBudget = (required: bigint, budget?: bigint) => {
  if (budget !== undefined && required > budget)
    throw new RecoveryBudgetExceededError(
      "Network fees rose above the recovery budget. Check the balance again before sending."
    )
}

/**
 * Quote the outer transaction. Double the base fee only. Keep an earlier
 * quote usable through a rise if it still buys this block and the full tip,
 * including the current data cost. The send uses the same explicit caps.
 */
export const readRecoveryTransaction = async ({
  chainId,
  client,
  data,
  gasLimit,
  budget,
  sending = false
}: {
  chainId: number
  client: SliceWalletPublicClient
  data: Hex | number
  gasLimit: bigint
  budget?: bigint
  sending?: boolean
}) => {
  const chain = client.chain ?? getSliceWalletChainPolicy(chainId).chain
  const [fees, overhead] = await Promise.all([
    getAction(
      client,
      estimateFeesPerGas,
      "estimateFeesPerGas"
    )({
      chain: { ...chain, fees: { baseFeeMultiplier: 2 } }
    }),
    readSliceWalletTransactionOverhead({ chainId, client, data, gasLimit })
  ])
  const { maxPriorityFeePerGas } = fees
  const baseFee = (fees.maxFeePerGas - maxPriorityFeePerGas) / 2n
  const gas = gasLimit + getSliceWalletRelayL1Gas(overhead.l1Gas)
  const extra = chargesSliceWalletRelayL1Gas(chainId) ? 0n : overhead.feeWei
  const affordable =
    budget === undefined ? fees.maxFeePerGas : (budget - extra) / gas
  const maxFeePerGas =
    affordable >= baseFee + maxPriorityFeePerGas &&
    affordable < fees.maxFeePerGas
      ? affordable
      : fees.maxFeePerGas
  const requiredEoaBalance = gas * maxFeePerGas + extra
  if (sending) assertRecoveryBudget(requiredEoaBalance, budget)
  return {
    transaction: { gas, maxFeePerGas, maxPriorityFeePerGas },
    requiredEoaBalance
  }
}
