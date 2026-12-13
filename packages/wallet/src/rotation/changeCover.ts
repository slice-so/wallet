import { getSliceWalletRelayOperationBatchGas } from "../relay/batch"
import { getSliceWalletRelayCoverGas } from "../relay/cover"
import type { SliceWalletRelayQuote } from "../types/relay"
import type { SliceWalletAccountChangeOperation } from "../types/rotation"
import {
  isWithinSliceWalletRelayBounds,
  priceSliceWalletAccountChangeOperation
} from "./changeSponsorship"

/**
 * An account change's operations (from `prepareSliceWalletAccountChange`,
 * before their approval) with what `payer`'s operation pays for first on
 * other chains: the relayer sends nothing there before that operation is
 * included, and sends what it paid for only within what it paid.
 *
 * - each chain of `catchUps` and `covered`: its catch-up (`catchUpWei`),
 *   which then leaves its operation;
 * - each chain of `covered`: its operation too, which then charges nothing
 *   and needs nothing on its chain, at the most the relayer's transaction
 *   for it costs there: the gas it is sent with
 *   (`getSliceWalletRelayOperationBatchGas`) and its `preVerificationGas`,
 *   which prices its bytes, at its own quote's most per gas;
 * - the payer's operation is priced again at `quote`, its chain's, with
 *   that on top, as gas at its price (`getSliceWalletRelayCoverGas`).
 *
 * Null where nothing can be paid for that way: the payer is one of those
 * chains, has catch-up of its own (it pays first: nothing goes before it),
 * names a paymaster (its data is for the gas it was asked with: ask the
 * paymaster again afterwards), or can't be priced with the cost on top
 * within its chain's envelope and the relayer's gas for one operation; or a
 * covered operation names a paymaster.
 */
export const coverSliceWalletAccountChangeOperations = ({
  catchUps = [],
  covered = [],
  operations,
  payer,
  proofLevels,
  quote
}: {
  /** The chains whose catch-up the payer pays for. */
  catchUps?: readonly number[]
  /** The chains whose operation, catch-up included, the payer pays for. */
  covered?: readonly number[]
  operations: readonly SliceWalletAccountChangeOperation[]
  payer: number
  /** The levels of the approval's proof the operations were priced with. */
  proofLevels: number
  /** The payer's chain's quote. */
  quote: SliceWalletRelayQuote
}): SliceWalletAccountChangeOperation[] | null => {
  const paying = operations.find(({ chainId }) => chainId === payer)
  const paidFor = (chainId: number) =>
    catchUps.includes(chainId) || covered.includes(chainId)
  if (
    paying === undefined ||
    paidFor(payer) ||
    (paying.catchUpWei ?? 0n) > 0n ||
    paying.userOperation.paymaster != null ||
    operations.some(
      ({ chainId, userOperation }) =>
        covered.includes(chainId) && userOperation.paymaster != null
    )
  )
    return null
  const costWei = operations.reduce((sum, operation) => {
    if (!paidFor(operation.chainId)) return sum
    const { userOperation } = operation
    // The relayer's transaction for it, and its bytes, which its own
    // preVerificationGas prices: at its quote's most per gas.
    const whole = covered.includes(operation.chainId)
      ? (getSliceWalletRelayOperationBatchGas(userOperation) +
          userOperation.preVerificationGas) *
        userOperation.maxFeePerGas
      : 0n
    return sum + whole + (operation.catchUpWei ?? 0n)
  }, 0n)
  const repaysGas =
    (paying.repaysGas ?? 0n) + getSliceWalletRelayCoverGas({ costWei, quote })
  const gas = priceSliceWalletAccountChangeOperation({
    chainId: payer,
    limits: paying.userOperation,
    proofLevels,
    quote,
    repaysGas,
    unsigned: paying.userOperation
  })
  if (gas === null) return null
  const priced = { ...paying.userOperation, ...gas }
  if (!isWithinSliceWalletRelayBounds(payer, priced)) return null
  return operations.map((operation) => {
    if (operation.chainId === payer)
      return { chainId: payer, repaysGas, userOperation: priced }
    if (!paidFor(operation.chainId)) return operation
    const { chainId, userOperation } = operation
    return covered.includes(chainId)
      ? {
          chainId,
          userOperation: {
            ...userOperation,
            maxFeePerGas: 0n,
            maxPriorityFeePerGas: 0n
          }
        }
      : { chainId, userOperation }
  })
}
