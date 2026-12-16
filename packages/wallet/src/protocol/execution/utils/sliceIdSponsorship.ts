import type { Address } from "viem"
import { isPaymasterAdmissionError } from "./paymasterRejection"

const sameUrl = (candidate: string, target: string) => {
  try {
    return new URL(candidate).href === target
  } catch {
    return false
  }
}

/**
 * The error, along `error`'s causes, that the paymaster at `paymasterUrl`
 * raised: its request failed, or it answered with a JSON-RPC error. viem keeps
 * the URL on either, so a failure of the bundler or of the account's
 * signature never reads as the paymaster's.
 */
const findPaymasterFailure = (error: unknown, paymasterUrl: string) => {
  const target = new URL(paymasterUrl).href
  let current = error
  for (let depth = 0; depth < 16; depth += 1) {
    if (typeof current !== "object" || current === null) return undefined
    if (
      "url" in current &&
      typeof current.url === "string" &&
      sameUrl(current.url, target)
    )
      return current
    current = "cause" in current ? current.cause : undefined
  }
  return undefined
}

/** Whether an error came from the paymaster at `paymasterUrl`. */
export const isSliceWalletPaymasterFailure = (
  error: unknown,
  paymasterUrl: string
) => findPaymasterFailure(error, paymasterUrl) !== undefined

/** The longest pause kept, whatever a paymaster asks. */
const maximumPauseMs = 60 * 60_000
/** Until when each Slice ID paymaster said it sponsors nothing on its chain. */
const pausedUntil = new Map<string, number>()

type Scope = { account: Address; chainId: number }
const refusalKey = (url: string, scope: Scope) =>
  JSON.stringify([
    new URL(url).href,
    scope.chainId,
    scope.account.toLowerCase()
  ])

// A bundler refuses one sender's operation. Workers share this map across requests.
const refusedUntil = new Map<string, number>()

/**
 * Where a bundler refused an operation because of the paymaster at `url`,
 * leaves that paymaster out of the account's operations on the chain for a
 * minute. Answers whether that was the refusal.
 */
export const noteSliceIdPaymasterRejection = <Failure>(
  error: Failure,
  url: string,
  scope: Scope,
  now = Date.now()
) => {
  if (!isPaymasterAdmissionError(error)) return false
  const key = refusalKey(url, scope)
  refusedUntil.delete(key)
  const oldest = refusedUntil.keys().next()
  if (refusedUntil.size >= 1024 && !oldest.done)
    refusedUntil.delete(oldest.value)
  refusedUntil.set(key, now + 60_000)
  return true
}

/**
 * Checks a paymaster's own pause and, with a scope, that sender's refusals.
 */
export const isSliceIdSponsorshipPaused = (
  paymasterUrl: string,
  now = Date.now(),
  scope?: Scope
) => {
  if (scope) {
    const key = refusalKey(paymasterUrl, scope)
    const until = refusedUntil.get(key)
    if (until !== undefined) {
      if (until > now) return true
      refusedUntil.delete(key)
    }
  }
  const key = new URL(paymasterUrl).href
  const until = pausedUntil.get(key)
  if (until === undefined) return false
  if (until > now) return true
  pausedUntil.delete(key)
  return false
}

/**
 * Keeps the pause a failure of Slice ID's paymaster names: its JSON-RPC
 * error's `data.retryAfter`, in seconds, which it sends when no provider
 * serves the chain's EntryPoint for now. A refusal of one operation names
 * none, and pauses nothing.
 */
export const keepSliceIdSponsorshipPause = (
  error: unknown,
  paymasterUrl: string,
  now = Date.now()
) => {
  const failure = findPaymasterFailure(error, paymasterUrl)
  if (
    failure === undefined ||
    !("data" in failure) ||
    typeof failure.data !== "object" ||
    failure.data === null ||
    !("retryAfter" in failure.data)
  )
    return
  const seconds = Number(failure.data.retryAfter)
  if (!Number.isFinite(seconds) || seconds <= 0) return
  pausedUntil.set(
    new URL(paymasterUrl).href,
    now + Math.min(seconds * 1000, maximumPauseMs)
  )
}

/**
 * An operation shown as sponsored was refused before admission.
 * The page shows the account’s fee and asks again before sending.
 */
export class SliceIdSponsorshipRefusedError extends Error {
  constructor(options?: ErrorOptions) {
    super("Slice ID doesn't cover this network fee now.", options)
    this.name = "SliceIdSponsorshipRefusedError"
  }
}

/**
 * A paymaster refusal happens before signing. Only a preparation callback
 * may also run again on a bundler refusal. A flow that already showed a
 * sponsored operation stops for review instead, even after signing.
 */
export const withSliceIdSponsorship = async <Result>(
  paymasterUrl: string | undefined,
  run: (paymasterUrl: string | undefined) => Promise<Result>,
  {
    unsponsored = "send",
    preparation
  }: { unsponsored?: "review" | "send"; preparation?: Scope } = {}
): Promise<Result> => {
  if (paymasterUrl === undefined) return run(undefined)
  if (isSliceIdSponsorshipPaused(paymasterUrl, Date.now(), preparation)) {
    // A page that showed the operation as sponsored shows the fee first.
    if (unsponsored === "review") throw new SliceIdSponsorshipRefusedError()
    return run(undefined)
  }
  try {
    return await run(paymasterUrl)
  } catch (error) {
    if (isSliceWalletPaymasterFailure(error, paymasterUrl))
      keepSliceIdSponsorshipPause(error, paymasterUrl)
    else if (preparation) {
      if (!noteSliceIdPaymasterRejection(error, paymasterUrl, preparation))
        throw error
    } else if (unsponsored !== "review" || !isPaymasterAdmissionError(error))
      throw error
    if (unsponsored === "review")
      throw new SliceIdSponsorshipRefusedError({ cause: error })
    return run(undefined)
  }
}
