import type { Address } from "viem"
import type { SliceIdSponsorshipRefusal } from "../../types/paymaster"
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

/** Keeps a pause of the paymaster at `paymasterUrl`, for `seconds` from now. */
export const pauseSliceIdSponsorship = (
  paymasterUrl: string,
  seconds: number,
  now = Date.now()
) => {
  if (!Number.isFinite(seconds) || seconds <= 0) return
  pausedUntil.set(
    new URL(paymasterUrl).href,
    now + Math.min(seconds * 1000, maximumPauseMs)
  )
}

type Scope = { account: Address; chainId: number }
const refusalKey = (url: string, scope: Scope) =>
  JSON.stringify([
    new URL(url).href,
    scope.chainId,
    scope.account.toLowerCase()
  ])

/** Both maps below are kept per account, and Workers share them across requests. */
const maximumRefusals = 1024
const keepRefusal = <Value>(
  refusals: Map<string, Value>,
  key: string,
  value: Value
) => {
  refusals.delete(key)
  const oldest = refusals.keys().next()
  if (refusals.size >= maximumRefusals && !oldest.done)
    refusals.delete(oldest.value)
  refusals.set(key, value)
}

/** Until when a bundler's refusal leaves a paymaster out of a sender's operations. */
const refusedUntil = new Map<string, number>()
/** The accounts whose free network fees a paymaster's last answer said are used. */
const allowanceUsed = new Map<string, true>()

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
  keepRefusal(refusedUntil, refusalKey(url, scope), now + 60_000)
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
 * Why the account pays an operation Slice ID's paymaster was asked for:
 * `unavailable` while the paymaster pauses, `allowance` where its last answer
 * said the account used its free network fees. Undefined where it sponsors
 * the account's operations, or doesn't sponsor this kind.
 */
export const getSliceIdSponsorshipRefusal = (
  paymasterUrl: string | undefined,
  scope: Scope
): SliceIdSponsorshipRefusal | undefined => {
  if (paymasterUrl === undefined) return undefined
  if (isSliceIdSponsorshipPaused(paymasterUrl, Date.now(), scope))
    return "unavailable"
  return allowanceUsed.has(refusalKey(paymasterUrl, scope))
    ? "allowance"
    : undefined
}

/** The `data` of the JSON-RPC error the paymaster at `paymasterUrl` answered. */
const readPaymasterErrorData = (
  error: unknown,
  paymasterUrl: string
): object => {
  const failure = findPaymasterFailure(error, paymasterUrl)
  return failure !== undefined &&
    "data" in failure &&
    typeof failure.data === "object" &&
    failure.data !== null
    ? failure.data
    : {}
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
  const data = readPaymasterErrorData(error, paymasterUrl)
  if ("retryAfter" in data)
    pauseSliceIdSponsorship(paymasterUrl, Number(data.retryAfter), now)
}

/**
 * An operation shown as sponsored was refused before admission.
 * The page shows the account’s fee and asks again before sending.
 */
export class SliceIdSponsorshipRefusedError extends Error {
  readonly reason: SliceIdSponsorshipRefusal

  constructor({
    reason = "unavailable",
    ...options
  }: ErrorOptions & { reason?: SliceIdSponsorshipRefusal } = {}) {
    super("Slice ID doesn't cover this network fee now.", options)
    this.name = "SliceIdSponsorshipRefusedError"
    this.reason = reason
  }
}

/**
 * A paymaster refusal happens before signing. Only a preparation callback
 * may also run again on a bundler refusal. A flow that already showed a
 * sponsored operation stops for review instead, even after signing. The
 * reason is kept for `scope`, the account whose operation it is.
 */
export const withSliceIdSponsorship = async <Result>(
  paymasterUrl: string | undefined,
  run: (paymasterUrl: string | undefined) => Promise<Result>,
  {
    unsponsored = "send",
    preparation,
    scope = preparation
  }: {
    unsponsored?: "review" | "send"
    preparation?: Scope
    scope?: Scope
  } = {}
): Promise<Result> => {
  if (paymasterUrl === undefined) return run(undefined)
  if (isSliceIdSponsorshipPaused(paymasterUrl, Date.now(), scope)) {
    // A page that showed the operation as sponsored shows the fee first.
    if (unsponsored === "review") throw new SliceIdSponsorshipRefusedError()
    return run(undefined)
  }
  const key = scope === undefined ? undefined : refusalKey(paymasterUrl, scope)
  if (key !== undefined) allowanceUsed.delete(key)
  let reason: SliceIdSponsorshipRefusal = "unavailable"
  try {
    return await run(paymasterUrl)
  } catch (error) {
    if (isSliceWalletPaymasterFailure(error, paymasterUrl)) {
      keepSliceIdSponsorshipPause(error, paymasterUrl)
      const data = readPaymasterErrorData(error, paymasterUrl)
      if ("reason" in data && data.reason === "allowance") {
        reason = "allowance"
        if (key !== undefined) keepRefusal(allowanceUsed, key, true)
      }
    } else if (preparation) {
      if (!noteSliceIdPaymasterRejection(error, paymasterUrl, preparation))
        throw error
    } else if (unsponsored !== "review" || !isPaymasterAdmissionError(error))
      throw error
    if (unsponsored === "review")
      throw new SliceIdSponsorshipRefusedError({ cause: error, reason })
    return run(undefined)
  }
}
