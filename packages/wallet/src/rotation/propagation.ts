import type { SliceWalletAccountTarget } from "../protocol/types/accountTarget"
import { sliceWalletRelayLimits } from "../relay/limits"
import type { SliceWalletAccountTargetCreation } from "../types/accountTarget"
import type {
  SliceWalletAccountChangeChain,
  SliceWalletAccountChangeOperation
} from "../types/rotation"
import { coverSliceWalletAccountChangeOperations } from "./changeCover"
import { getSliceWalletReplayablePrefund } from "./operation"

/** Price a relay batch before signing. Send the resulting operations together.
 * A deployment or replay needed before an operation must be covered first.
 * When no single payer fits, preserve independently payable chains and
 * report the rest so a caller can disclose partial coverage before approval.
 */
export const planSliceWalletRelayPropagation = async ({
  chains: changeChains,
  operations: input,
  paymentPolicy = "prefer-single",
  proofLevels,
  sponsor = async (operation) => operation,
  sponsored = () => false
}: {
  chains: readonly (Pick<SliceWalletAccountChangeChain, "chainId" | "quote"> & {
    state: Pick<SliceWalletAccountChangeChain["state"], "funds">
  })[]
  operations: readonly SliceWalletAccountChangeOperation[]
  /** Keep independently funded chains independent when only shortfalls need cover. */
  paymentPolicy?: "prefer-single" | "shortfalls-only"
  proofLevels: number
  sponsor?: (
    operation: SliceWalletAccountChangeOperation
  ) => Promise<SliceWalletAccountChangeOperation>
  sponsored?: (chainId: number) => boolean
}) => {
  const quoteFor = (id: number) =>
    changeChains.find((chain) => chain.chainId === id)?.quote ?? null
  if (input.length > sliceWalletRelayLimits.operations)
    throw new Error(
      "A payer and its covered operations must fit one relay request."
    )
  if (
    new Set(changeChains.map((chain) => chain.chainId)).size !==
      changeChains.length ||
    new Set(input.map((op) => op.chainId)).size !== input.length ||
    input.some(
      (op) =>
        !quoteFor(op.chainId) ||
        op.userOperation.sender.toLowerCase() !==
          input[0]?.userOperation.sender.toLowerCase()
    )
  )
    throw new Error(
      "Relay propagation requires one quoted operation per chain for one account."
    )
  const blockedChains = new Set<number>()
  /** What the account lacks to pay an operation itself; 0 when it doesn't. */
  const lacking = ({
    chainId,
    userOperation
  }: SliceWalletAccountChangeOperation): bigint => {
    const funds = changeChains.find((chain) => chain.chainId === chainId)?.state
      .funds
    const prefund = getSliceWalletReplayablePrefund(userOperation)
    const held = funds === undefined ? null : funds.balance + funds.deposit
    return userOperation.paymaster == null && held !== null && held < prefund
      ? prefund - held
      : 0n
  }
  const under = input
    // Where Slice sponsors the chain, it pays the chain's catch-up.
    .map(
      ({ catchUpWei, ...operation }): SliceWalletAccountChangeOperation =>
        catchUpWei === undefined || sponsored(operation.chainId)
          ? operation
          : { ...operation, catchUpWei }
    )
  // The relayer sends a chain's catch-up, its deployment and the copies it
  // lacks, only once another chain's operation paid for it: one whose
  // chain needs nothing before it, priced again with that cost on top
  // before the paymaster is asked. Chain by chain, the cheapest first, each
  // takes the first such operation the account can pay with it, else the
  // first that can be priced with it (the paymaster's to pay). The relayer
  // takes all a chain sends paid for by one operation (`carriedBy`). A
  // chain nothing pays for first isn't sent.
  const behind = new Set(
    under.flatMap(({ catchUpWei, chainId }) =>
      (catchUpWei ?? 0n) > 0n ? [chainId] : []
    )
  )
  const carriedBy = new Map<number, number>()
  let carried = under
  for (const { chainId } of under
    .filter((operation) => behind.has(operation.chainId))
    .sort((left, right) =>
      (left.catchUpWei ?? 0n) < (right.catchUpWei ?? 0n)
        ? -1
        : (left.catchUpWei ?? 0n) > (right.catchUpWei ?? 0n)
          ? 1
          : 0
    )) {
    let chosen: { payer: number; priced: typeof carried } | null = null
    for (const { chainId: payer } of carried) {
      const quote = quoteFor(payer)
      if (behind.has(payer) || sponsored(payer) || quote === null) continue
      const priced = coverSliceWalletAccountChangeOperations({
        catchUps: [chainId],
        operations: carried,
        payer,
        proofLevels,
        quote
      })
      const paying = priced?.find((operation) => operation.chainId === payer)
      if (priced == null || paying === undefined) continue
      if (lacking(paying) === 0n) {
        chosen = { payer, priced }
        break
      }
      chosen ??= { payer, priced }
    }
    if (chosen === null) continue
    carried = chosen.priced
    carriedBy.set(chainId, chosen.payer)
  }
  const blocked = (chainId: number) => {
    blockedChains.add(chainId)
    return false
  }
  // Slice ID's paymaster is asked for each, every chain at once.
  const signed = await Promise.all(
    carried
      .filter(
        ({ catchUpWei, chainId }) =>
          (catchUpWei ?? 0n) === 0n || blocked(chainId)
      )
      .map((operation) => sponsor(operation))
  )
  // Prefer one funded chain. The relayer verifies the signed fee and
  // releases the other operations only after an included, successful payment.
  // Never reprice a paymaster's signed data or depend on a chain needing catch-up.
  if (
    paymentPolicy === "prefer-single" &&
    signed.length === under.length &&
    signed.length > 1 &&
    signed.every(
      (op) => !sponsored(op.chainId) && op.userOperation.paymaster == null
    )
  ) {
    for (const { chainId: payer } of under) {
      const quote = quoteFor(payer)
      if (
        !quote ||
        changeChains.find((chain) => chain.chainId === payer)?.state.funds ===
          undefined
      )
        continue
      const priced = coverSliceWalletAccountChangeOperations({
        covered: under
          .filter((op) => op.chainId !== payer)
          .map((op) => op.chainId),
        operations: under,
        payer,
        proofLevels,
        quote
      })
      const paying = priced?.find((op) => op.chainId === payer)
      if (priced && paying && lacking(paying) === 0n)
        return {
          operations: priced,
          blockedChains,
          shortfalls: new Map<number, bigint>()
        }
    }
  }
  // Where the paymaster doesn't pay and the account can't, a chain's
  // operation the account pays itself pays for it: it is priced again with
  // that cost on top, the covered one charges nothing, and the relayer sends
  // it once the payer's is included. Chain by chain, the cheapest first,
  // each takes the first payer that can still hold the cost, with what it
  // covers already: for a chain whose catch-up one already pays for, that
  // one alone. Where Slice sponsors the chain, Slice pays instead.
  const unpaid = signed
    .filter(
      (operation) => lacking(operation) > 0n && !sponsored(operation.chainId)
    )
    .map((operation) => ({
      chainId: operation.chainId,
      cost: getSliceWalletReplayablePrefund(operation.userOperation)
    }))
    .sort((left, right) =>
      left.cost < right.cost ? -1 : left.cost > right.cost ? 1 : 0
    )
    .map(({ chainId }) => chainId)
  let covered = signed
  const coveredChains: number[] = []
  for (const chainId of unpaid) {
    const carrier = carriedBy.get(chainId)
    const payers = covered.filter(
      (operation) =>
        !coveredChains.includes(operation.chainId) &&
        (paymentPolicy !== "shortfalls-only" ||
          !sponsored(operation.chainId)) &&
        !behind.has(operation.chainId) &&
        (carrier === undefined || operation.chainId === carrier) &&
        operation.userOperation.paymaster == null &&
        lacking(operation) === 0n
    )
    for (const { chainId: payer } of payers) {
      const quote = quoteFor(payer)
      if (quote === null) continue
      const priced = coverSliceWalletAccountChangeOperations({
        covered: [chainId],
        operations: covered,
        payer,
        proofLevels,
        quote
      })
      const paying = priced?.find((operation) => operation.chainId === payer)
      if (priced == null || paying === undefined || lacking(paying) > 0n)
        continue
      covered = priced
      coveredChains.push(chainId)
      carriedBy.set(chainId, payer)
      break
    }
  }
  // Where nothing pays, the operation is signed for nothing and named before
  // the prompt with the ETH to add, except where Slice sponsors the chain
  // and a new target's catch-up copy goes there at no fee to the account.
  // What an operation left out was to pay for first isn't sent either.
  const shortOf = new Map(
    covered.map((operation) => [operation.chainId, lacking(operation)])
  )
  const shortfalls = new Map<number, bigint>()
  const operations = covered.filter(({ chainId }) => {
    const carrier = carriedBy.get(chainId)
    if (carrier !== undefined && (shortOf.get(carrier) ?? 0n) > 0n)
      return blocked(chainId)
    const short = shortOf.get(chainId) ?? 0n
    if (short > 0n) {
      shortfalls.set(chainId, short)
      return false
    }
    return true
  })
  return { operations, blockedChains, shortfalls }
}

/** A chain can wait for first use only for additive changes. Even an empty
 * account can receive tokens, so keep every revocation and key move eager.
 * A caller also marks required chains (login, stops, explicit actions).
 */
export const canDeferSliceWalletDeployment = ({
  chain,
  creation,
  previous,
  required,
  target
}: {
  chain: Pick<SliceWalletAccountChangeChain, "evictions" | "state">
  creation: SliceWalletAccountTargetCreation
  previous: SliceWalletAccountTargetCreation | null
  required: boolean
  target: SliceWalletAccountTarget
}) => {
  const { funds, deployed } = chain.state
  if (
    required ||
    deployed ||
    chain.evictions?.length ||
    funds?.balance !== 0n ||
    funds.deposit !== 0n ||
    target.removed.length ||
    target.recovery ||
    creation.recovery ||
    previous?.recovery
  )
    return false
  return [...creation.owners, ...(previous?.owners ?? [])].every((held) =>
    target.owners.some(
      (owner) => owner.publicKey.toLowerCase() === held.publicKey.toLowerCase()
    )
  )
}
