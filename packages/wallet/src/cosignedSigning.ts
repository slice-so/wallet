import { type Hex, hexToBytes, isAddressEqual } from "viem"
import { getUserOperationHash } from "viem/account-abstraction"
import { assertSliceWalletExecutionSafety } from "./executionSafety"
import { decodeErc7579WalletCalls } from "./protocol/calls"
import { sliceWalletEntryPoint } from "./protocol/constants"
import { getSliceWalletAccountPaidMaxFee } from "./protocol/execution/chainPolicy"
import { validateSliceWalletCheckoutSessionCalls } from "./protocol/execution/commerce/checkout"
import { sliceWalletManagementCoSignValiditySec } from "./protocol/execution/session"
import { hashSliceWalletCoSignRequest } from "./protocol/frame/messages"
import {
  encodeSliceWalletSessionProposal,
  hashSliceWalletSessionProposal
} from "./protocol/p256Server"
import { assertWalletCallsMatchPolicy } from "./protocol/policy"
import { signSliceWalletSessionKey } from "./protocol/sessionKey"
import type { SliceWalletFrameSession } from "./protocol/types/frame"
import type { SliceWalletLeanSphincsOptions } from "./protocol/types/leanSphincs"
import type {
  SliceWalletFrameRequest,
  SliceWalletSignerFrameControllerOptions
} from "./types/frame"
import type { SliceWalletCosignedSigner } from "./types/permission"

/**
 * The session's TimestampPolicy window as EntryPoint v0.9 and Kernel enforce
 * it: open strictly after `validAfter`. Signing stops before `validUntil`.
 */
const isCosignedSessionCurrent = (
  session: SliceWalletFrameSession,
  timestamp: number
) => timestamp > session.policy.validAfter && timestamp < session.expiresAt

/**
 * A store-management key's calls, held to its policy as the chain holds
 * them; its hook checks the stores they reach as they run.
 */
const assertManagementCalls = (
  session: SliceWalletFrameSession,
  callData: Hex,
  decodeCalls: NonNullable<
    SliceWalletSignerFrameControllerOptions["decodeScopedCalls"]
  >
) => {
  if (
    !isAddressEqual(session.policy.account, session.account) ||
    session.policy.chainId !== session.chainId ||
    session.policy.grantKind !== session.grantKind ||
    session.policy.validUntil !== session.expiresAt
  )
    throw new Error("Wallet session metadata does not match its policy.")
  assertWalletCallsMatchPolicy(decodeCalls(callData), session.policy)
}

/**
 * The browser frame and hosted wallet sign for co-signed keys with the same
 * checks: a checkout key's calls are payments, a store-management key's are
 * its policy's. The key is leanSPHINCS (`generateSliceWalletSessionKey`): its
 * proposal binds the most the operation charges the account.
 */
export const createSliceWalletCosignedSigner = ({
  appOrigin,
  privateKey,
  session,
  leanSphincs,
  now = () => Math.floor(Date.now() / 1000),
  decodeScopedCalls = decodeErc7579WalletCalls,
  validateCheckoutCalls = validateSliceWalletCheckoutSessionCalls
}: {
  appOrigin: string
  privateKey: Uint8Array
  session: SliceWalletFrameSession
  leanSphincs?: SliceWalletLeanSphincsOptions
  now?: () => number
  decodeScopedCalls?: SliceWalletSignerFrameControllerOptions["decodeScopedCalls"]
  validateCheckoutCalls?: SliceWalletSignerFrameControllerOptions["validateCheckoutCalls"]
}): SliceWalletCosignedSigner => {
  const sign = (message: Uint8Array) =>
    signSliceWalletSessionKey({ leanSphincs, message, privateKey })
  return {
    async signManagementOperation({ userOperation, validUntil }) {
      if (session.grantKind !== "management")
        throw new Error(
          "Only store-management keys sign management operations."
        )
      if (!isCosignedSessionCurrent(session, now()))
        throw new Error("Wallet session is not currently valid.")
      if (!isAddressEqual(userOperation.sender, session.account))
        throw new Error(
          "User operation sender does not match the wallet session."
        )
      // Slice co-signs within this window, and only before the key ends, so
      // no proposal outlives either.
      if (
        validUntil <= now() ||
        validUntil >
          Math.min(
            now() + sliceWalletManagementCoSignValiditySec,
            session.expiresAt - 1
          )
      )
        throw new Error("Proposal validity is outside the co-sign window.")
      assertManagementCalls(session, userOperation.callData, decodeScopedCalls)
      assertSliceWalletExecutionSafety({
        chainId: session.chainId,
        userOperation
      })
      const proposal = {
        account: session.account,
        callData: userOperation.callData,
        chainId: session.chainId,
        maxAccountFee: getSliceWalletAccountPaidMaxFee(userOperation),
        nonce: userOperation.nonce,
        permissionId: session.permissionId,
        validUntil
      }
      const proposalHash = hashSliceWalletSessionProposal(proposal)
      const signature = await sign(
        hexToBytes(encodeSliceWalletSessionProposal(proposal))
      )
      return {
        proposalHash,
        signature,
        userOperationHash: getUserOperationHash({
          chainId: session.chainId,
          entryPointAddress: sliceWalletEntryPoint.address,
          entryPointVersion: sliceWalletEntryPoint.version,
          userOperation: { ...userOperation, signature: "0x" }
        })
      }
    },
    async signCoSignRequest(
      params: Extract<
        SliceWalletFrameRequest,
        { method: "signCoSignRequest" }
      >["params"]
    ) {
      if (session.grantKind !== "checkout") {
        throw new Error("Only checkout sessions may request co-signing.")
      }
      if (!isCosignedSessionCurrent(session, now()))
        throw new Error("Checkout session is not currently valid.")
      if (
        params.challengeIssuedAt > now() ||
        params.challengeExpiresAt <= now() ||
        params.challengeExpiresAt > params.challengeIssuedAt + 120 ||
        params.validUntil <= now() ||
        params.validUntil > params.challengeExpiresAt ||
        params.validUntil > session.expiresAt ||
        params.windowStart > params.challengeIssuedAt ||
        params.windowEndExclusive <= params.challengeIssuedAt ||
        (session.checkout?.limits !== undefined &&
          params.validUntil >= params.windowEndExclusive)
      ) {
        throw new Error("Co-sign challenge expiration is invalid.")
      }
      if (!isAddressEqual(params.userOperation.sender, session.account)) {
        throw new Error(
          "User operation sender does not match the wallet session."
        )
      }
      validateCheckoutCalls(
        decodeScopedCalls(params.userOperation.callData),
        session
      )
      assertSliceWalletExecutionSafety({
        chainId: session.chainId,
        userOperation: params.userOperation
      })
      const userOperationHash = getUserOperationHash({
        chainId: session.chainId,
        entryPointAddress: sliceWalletEntryPoint.address,
        entryPointVersion: sliceWalletEntryPoint.version,
        userOperation: {
          ...params.userOperation,
          signature: "0x"
        }
      })
      const proposal = {
        account: session.account,
        callData: params.userOperation.callData,
        chainId: session.chainId,
        maxAccountFee: getSliceWalletAccountPaidMaxFee(params.userOperation),
        nonce: params.userOperation.nonce,
        permissionId: session.permissionId,
        validUntil: params.validUntil
      }
      const proposalHash = hashSliceWalletSessionProposal(proposal)
      const digest = hashSliceWalletCoSignRequest({
        accountNonce: params.userOperation.nonce,
        appOrigin: appOrigin,
        challenge: params.challenge,
        challengeExpiresAt: params.challengeExpiresAt,
        challengeIssuedAt: params.challengeIssuedAt,
        walletPermissionId: params.walletPermissionId,
        proposalHash,
        session: session,
        userOperationHash,
        validUntil: params.validUntil,
        windowEndExclusive: params.windowEndExclusive,
        windowId: params.windowId,
        windowStart: params.windowStart
      })
      const proofSignature = await sign(hexToBytes(digest))
      const signature = await sign(
        hexToBytes(encodeSliceWalletSessionProposal(proposal))
      )
      return {
        proofSignature,
        proposalHash,
        signature,
        userOperationHash
      }
    }
  }
}
