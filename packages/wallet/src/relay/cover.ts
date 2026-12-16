import { type Hex, size } from "viem"
import { getSliceWalletAccountCreationGas } from "../rotation/estimate"
import type { SliceWalletRelayQuote } from "../types/relay"
import { getSliceWalletRelayOperationBatchGas } from "./batch"
import { sliceWalletRelayLimits } from "./limits"

const ceilDiv = (numerator: bigint, denominator: bigint) =>
  denominator === 0n ? 0n : (numerator + denominator - 1n) / denominator

/**
 * The most the relayer's own transaction for an operation costs on its
 * chain, in wei at the chain's quote: the gas it is sent with
 * (`getSliceWalletRelayOperationBatchGas`) and its bytes in `handleOps`
 * (`size`) at the quote's price for one (`perByte`, calldata gas and the
 * chain's data fee), all at the quote's most per gas. What another chain's
 * operation pays first for a transaction the relayer sends with nothing in
 * it repaying it: an operation that charges no fee, or a catch-up copy.
 */
export const getSliceWalletRelayTransactionCost = ({
  quote,
  size: bytes,
  userOperation
}: {
  quote: Pick<SliceWalletRelayQuote, "maxFeePerGas" | "preVerificationGas">
  /** The operation's bytes in `handleOps` (`getSliceWalletRelayOperationSize`). */
  size: number
  userOperation: Parameters<typeof getSliceWalletRelayOperationBatchGas>[0]
}) =>
  (getSliceWalletRelayOperationBatchGas(userOperation) +
    quote.preVerificationGas.perByte * BigInt(bytes)) *
  quote.maxFeePerGas

/**
 * What a chain's catch-up costs the relayer there at most, in wei at the
 * chain's quote, for another chain's operation to pay first: each of
 * `copies` as `copy` (a change's verification and call budget, and its
 * bytes in `handleOps`) sent in a transaction of its own
 * (`getSliceWalletRelayTransactionCost`), and, with `deployment` (the
 * creation's factory data and the guardians of the recovery method it
 * installs), the relayer's deployment at the most it is sent with: the
 * creation's budget (`getSliceWalletAccountCreationGas`) with the relayer's
 * room (`gasHeadroom`), within `deploymentGas`, its transaction's `fixed`
 * gas and its bytes at the quote's price for one.
 */
export const getSliceWalletRelayCatchUpCost = ({
  copies,
  copy,
  deployment = null,
  quote
}: {
  copies: number
  copy: { callGasLimit: bigint; size: number; verificationGasLimit: bigint }
  deployment?: { factoryData: Hex; guardians: number; owners?: number } | null
  quote: Pick<SliceWalletRelayQuote, "maxFeePerGas" | "preVerificationGas">
}) => {
  const each = getSliceWalletRelayTransactionCost({
    quote,
    size: copy.size,
    userOperation: copy
  })
  if (deployment === null) return BigInt(copies) * each
  const { denominator, numerator } = sliceWalletRelayLimits.gasHeadroom
  const creation = ceilDiv(
    getSliceWalletAccountCreationGas(deployment.guardians, deployment.owners) *
      numerator,
    denominator
  )
  const deploymentGas =
    (creation < sliceWalletRelayLimits.deploymentGas
      ? creation
      : sliceWalletRelayLimits.deploymentGas) +
    quote.preVerificationGas.fixed +
    quote.preVerificationGas.perByte * BigInt(size(deployment.factoryData))
  return BigInt(copies) * each + deploymentGas * quote.maxFeePerGas
}

/**
 * The gas at a chain's quote that repays `costWei` spent on other chains,
 * charged in full by EntryPoint in the operation that pays first: at the
 * price the quote expects EntryPoint to charge for each gas unit (the base
 * fee and its priority fee), its base fee taken as low as it may fall
 * before that operation is included (`paymentBaseFeeFall`), so what it
 * repays still holds then.
 */
export const getSliceWalletRelayCoverGas = ({
  costWei,
  quote
}: {
  costWei: bigint
  quote: Pick<SliceWalletRelayQuote, "maxFeePerGas" | "maxPriorityFeePerGas">
}) => {
  const { denominator, numerator } = sliceWalletRelayLimits.paymentBaseFeeFall
  const baseFeePerGas = (quote.maxFeePerGas - quote.maxPriorityFeePerGas) / 2n
  const fallen = baseFeePerGas - ceilDiv(baseFeePerGas * numerator, denominator)
  return ceilDiv(costWei, fallen + quote.maxPriorityFeePerGas)
}
