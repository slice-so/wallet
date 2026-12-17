import { type Hex, keccak256 } from "viem"
import { createSliceWalletCosignedSigner } from "../cosignedSigning"
import { SliceWalletCheckoutKeyBusyError } from "../execution/utils/slicePermissionErrors"
import type { SliceWalletFrameSessionKey } from "../protocol/index"
import type {
  SliceWalletCosignedSigner,
  SliceWalletSessionStore,
  SliceWalletStoredCheckoutKey,
  SliceWalletStoredSession
} from "../types"

/**
 * Whether a checkout key may co-sign a payment at `nonce`: its last payment
 * can no longer take that nonce, because the chain moved past it (the new
 * operation's nonce, read from the chain, is above it) or its validity
 * ended; or this is that same payment, which the account pays in place of
 * its paymaster: at one nonce, only one of them runs. A best-effort local
 * check: the record is read, checked and written
 * in separate steps, so two documents can still race between them; the
 * API's nonce lineage is what refuses a second payment at one nonce.
 */
const isSliceWalletCheckoutKeyNonceOpen = ({
  accountPaidCallsHash,
  checkoutKey,
  nonce,
  now
}: {
  /** The payment's calls, where no paymaster pays its fee. */
  accountPaidCallsHash: Hex | undefined
  checkoutKey: SliceWalletStoredCheckoutKey | undefined
  nonce: bigint
  now: number
}) => {
  const payment = checkoutKey?.payment
  return (
    payment === undefined ||
    payment.validUntil <= now ||
    nonce > BigInt(payment.nonce) ||
    (nonce === BigInt(payment.nonce) &&
      accountPaidCallsHash !== undefined &&
      payment.sponsoredCallsHash === accountPaidCallsHash)
  )
}

/**
 * The co-signed signer of a stored key. A checkout key journals what it
 * co-signs: each payment is written on the key's record before its proof
 * leaves, and a
 * nonce its last payment can still take is refused
 * (`SliceWalletCheckoutKeyBusyError`): the passkey pays that one. The signer frame and
 * Slice ID's own documents sign through it, so the journal moves with the
 * key.
 */
export const createSliceWalletStoredCosignedSigner = ({
  appOrigin,
  record,
  sessionStore,
  ...options
}: Omit<
  Parameters<typeof createSliceWalletCosignedSigner>[0],
  "privateKey" | "session"
> & {
  /** The origin whose store holds the key. */
  appOrigin: string
  record: SliceWalletStoredSession
  sessionStore: SliceWalletSessionStore
}): SliceWalletCosignedSigner => {
  const now = options.now ?? (() => Math.floor(Date.now() / 1000))
  const signer = createSliceWalletCosignedSigner({
    ...options,
    privateKey: record.privateKey,
    session: record.session
  })
  const key = {
    account: record.session.account,
    chainId: record.session.chainId,
    grantKind: record.session.grantKind
  } satisfies SliceWalletFrameSessionKey
  return {
    signManagementOperation: signer.signManagementOperation,
    signCoSignRequest: async (params) => {
      // Read again: another document may have paid with this key since.
      const current = await sessionStore.get(appOrigin, key)
      if (
        current === null ||
        current.session.signerId.toLowerCase() !==
          record.session.signerId.toLowerCase()
      )
        throw new Error("The checkout key is unavailable.")
      const callsHash = keccak256(params.userOperation.callData)
      const sponsored = params.userOperation.paymaster !== undefined
      if (
        !isSliceWalletCheckoutKeyNonceOpen({
          accountPaidCallsHash: sponsored ? undefined : callsHash,
          checkoutKey: current.checkoutKey,
          nonce: params.userOperation.nonce,
          now: now()
        })
      )
        throw new SliceWalletCheckoutKeyBusyError()
      const signed = await signer.signCoSignRequest(params)
      const journaled = await sessionStore.updateCheckoutKey(key, {
        checkoutKey: {
          ...current.checkoutKey,
          payment: {
            nonce: params.userOperation.nonce.toString(),
            ...(sponsored ? { sponsoredCallsHash: callsHash } : {}),
            userOperationHash: signed.userOperationHash,
            validUntil: params.validUntil
          }
        },
        pending: false,
        signerId: record.session.signerId
      })
      if (journaled === null)
        throw new Error("The checkout key's payment couldn't be recorded.")
      return signed
    }
  }
}
