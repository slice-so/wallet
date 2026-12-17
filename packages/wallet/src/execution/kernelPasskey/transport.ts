import {
  type Address,
  encodeAbiParameters,
  formatEther,
  type Hex,
  isAddressEqual,
  keccak256,
  parseAbiParameters,
  zeroAddress
} from "viem"
import type {
  PrepareUserOperationParameterType,
  SmartAccount,
  UserOperation
} from "viem/account-abstraction"
import { base } from "viem/chains"
import { getSliceWalletPaymasterUrl } from "../../protocol/chains"
import {
  normalizeSliceWalletUserOperation,
  sliceKernelPasskeyBackend
} from "../../protocol/execution"
import {
  isSliceIdSponsorshipPaused,
  isSliceWalletPaymasterFailure,
  keepSliceIdSponsorshipPause,
  noteSliceIdPaymasterRejection
} from "../../protocol/execution/utils/sliceIdSponsorship"
import type {
  CreateSliceKernelPasskeyTransportParameters,
  SliceAccountClientCall,
  SliceAccountClientExecutionRequest,
  SliceAccountClientPaymasterContext,
  SliceAccountClientTransport,
  SliceKernelPasskeyPaymasterClient
} from "../../types/accountClient"
import type { SliceWalletManagementCoSignResult } from "../../types/permission"
import {
  getSliceBundlerAdmissionRejectionReason,
  getSliceBundlerRetryReason
} from "../utils/bundlerRejection"
import { SliceAccountClientExecutionError } from "../utils/sliceAccountClient"
import {
  createDefaultSliceKernelPasskeyBundlerClient,
  createDefaultSliceKernelPasskeyPaymasterClient
} from "./clients"
import { submitObservedUserOperation } from "./observedSubmission"

type SliceKernelPasskeyPrepareUserOperationParameters = {
  account: SmartAccount
  paymaster?: SliceKernelPasskeyPaymasterClient
  paymasterContext?: SliceAccountClientPaymasterContext
  parameters?: readonly PrepareUserOperationParameterType[]
} & (
  | {
      callData: Hex
      calls?: never
      factory?: Address
      factoryData?: Hex
      nonce: bigint
    }
  | { callData?: never; calls: readonly SliceAccountClientCall[] }
)

const normalizeAddress = (address: string) => address.toLowerCase()

const assertSliceKernelExecutionRequest = ({
  account,
  chainId,
  request
}: {
  account: SmartAccount
  chainId: number
  request: SliceAccountClientExecutionRequest
}) => {
  if (request.backend !== sliceKernelPasskeyBackend) {
    throw new SliceAccountClientExecutionError(
      "Kernel passkey transport received an unsupported backend.",
      { wasBroadcast: false }
    )
  }
  if (normalizeAddress(request.account) !== normalizeAddress(account.address)) {
    throw new SliceAccountClientExecutionError(
      "Kernel passkey transport received a mismatched account.",
      { wasBroadcast: false }
    )
  }
  if (request.chainId !== chainId) {
    throw new SliceAccountClientExecutionError(
      "Kernel passkey transport received a mismatched chain.",
      { wasBroadcast: false }
    )
  }
}

const canonicalizePaymasterContext = (
  value: SliceAccountClientPaymasterContext
): { canonicalHash: Hex; value: SliceAccountClientPaymasterContext } => {
  const visit = (
    input: SliceAccountClientPaymasterContext
  ): SliceAccountClientPaymasterContext => {
    if (typeof input === "number" && !Number.isFinite(input)) {
      throw new Error("Paymaster context contains a non-finite number.")
    }
    if (Array.isArray(input)) return Object.freeze(input.map(visit))
    if (typeof input !== "object" || input === null) return input
    return Object.freeze(
      Object.fromEntries(
        Object.entries(input)
          .sort(([left], [right]) => left.localeCompare(right))
          .map(([key, item]) => [key, visit(item)])
      )
    )
  }
  const canonical = visit(value)
  return {
    canonicalHash: keccak256(
      new TextEncoder().encode(JSON.stringify(canonical))
    ),
    value: canonical
  }
}

const getUserOperationProposalKey = ({
  paymasterContextHash,
  paymasterUrl,
  userOperation
}: {
  paymasterContextHash?: Hex
  paymasterUrl?: string
  userOperation: UserOperation<"0.9">
}) =>
  keccak256(
    encodeAbiParameters(
      parseAbiParameters(
        "address sender, uint256 nonce, bytes callData, address factory, bytes factoryData, string paymasterUrl, bytes32 paymasterContextHash"
      ),
      [
        userOperation.sender,
        userOperation.nonce,
        userOperation.callData,
        userOperation.factory ?? zeroAddress,
        userOperation.factoryData ?? "0x",
        paymasterUrl ?? "",
        paymasterContextHash ?? keccak256("0x")
      ]
    )
  )

const assertRetryPreservesProposal = ({
  original,
  retried
}: {
  original: UserOperation<"0.9">
  retried: UserOperation<"0.9">
}) => {
  if (
    original.sender.toLowerCase() !== retried.sender.toLowerCase() ||
    original.nonce !== retried.nonce ||
    original.callData.toLowerCase() !== retried.callData.toLowerCase() ||
    (original.factory ?? zeroAddress).toLowerCase() !==
      (retried.factory ?? zeroAddress).toLowerCase() ||
    (original.factoryData ?? "0x").toLowerCase() !==
      (retried.factoryData ?? "0x").toLowerCase()
  ) {
    throw new Error("Repriced user operation changed proposal-bound fields.")
  }
}

// Refusals of Slice's co-signer that the passkey can approve: fees past the
// key's network-fee allowance, or whose allowance couldn't be read, or gas
// past the chain's envelope.
const passkeyApprovesRejection =
  /\b(?:fee_allowance_exceeded|fee_setting_unavailable|gas_limits_exceeded)\b/
// The account can't fund an operation no paymaster pays (EntryPoint AA21).
const unfundedRejection = /\bAA21\b|didn't pay prefund|insufficient funds/i

const getErrorMessages = (error: Error) => {
  const messages: string[] = []
  const seen = new Set<Error>()
  let current: Error | undefined = error
  while (current !== undefined && !seen.has(current)) {
    seen.add(current)
    messages.push(current.message)
    current = current.cause instanceof Error ? current.cause : undefined
  }
  return messages.join(" ")
}

/**
 * Why an operation that failed before it was sent goes to the passkey
 * instead: its co-signer's refusal the passkey can approve, or an account that
 * can't pay the fee no paymaster pays, which the passkey's ceremony asks to
 * fund. Undefined leaves the failure as it is.
 */
const getPreparationFallbackReason = (error: Error, accountPays: boolean) => {
  const messages = getErrorMessages(error)
  if (passkeyApprovesRejection.test(messages)) return "outside-policy" as const
  const refusal = getSliceBundlerAdmissionRejectionReason(error)
  if (
    accountPays &&
    (refusal === "unfunded" ||
      (refusal === null && unfundedRejection.test(messages)))
  )
    return "unfunded" as const
  return undefined
}

const toPreBroadcastExecutionError = (
  error: Error,
  fallbackReason?: "bundler-rejected" | "outside-policy" | "unfunded",
  refused?: { account: Address; userOperationHash: Hex }
) =>
  new SliceAccountClientExecutionError(error.message, {
    cause: error,
    ...(fallbackReason === undefined ? {} : { fallbackReason }),
    ...refused,
    wasBroadcast: false
  })

const submissionError = (error: Error, operation: UserOperation<"0.9">) => {
  const reason = getSliceBundlerAdmissionRejectionReason(error)
  if (reason === null) return error
  return toPreBroadcastExecutionError(
    error,
    operation.paymaster === undefined ? reason : "bundler-rejected"
  )
}

export const createSliceKernelPasskeyTransport = ({
  account,
  bundlerUrl,
  chain = base,
  client,
  createBundlerClient = createDefaultSliceKernelPasskeyBundlerClient,
  createPaymasterClient = createDefaultSliceKernelPasskeyPaymasterClient,
  beforeSubmitUserOperation,
  fetchSponsorshipRequest,
  onUserOperationEvent
}: CreateSliceKernelPasskeyTransportParameters): SliceAccountClientTransport => {
  const bundlerClient = createBundlerClient({ bundlerUrl, chain, client })
  type ReceiptCandidate = {
    hash: Hex
    feeQuote?: SliceWalletManagementCoSignResult["feeQuote"]
  }
  const acceptedByProposal = new Map<Hex, readonly ReceiptCandidate[]>()
  const receiptCandidatesByHash = new Map<Hex, readonly ReceiptCandidate[]>()

  const trackAccepted = (
    proposalKey: Hex,
    hash: Hex,
    operation: UserOperation<"0.9">,
    previous: readonly ReceiptCandidate[] = []
  ) => {
    const candidates = [
      ...previous.filter((candidate) => candidate.hash !== hash),
      { hash, feeQuote: account.takeFeeQuote?.(operation) }
    ]
    acceptedByProposal.set(proposalKey, candidates)
    for (const candidate of candidates)
      receiptCandidatesByHash.set(candidate.hash, candidates)
  }

  const prepare = async (
    parameters: SliceKernelPasskeyPrepareUserOperationParameters
  ) => {
    if (!bundlerClient.prepareUserOperation) {
      throw new Error("Bundler client cannot prepare user operations.")
    }
    return {
      ...normalizeSliceWalletUserOperation(
        await bundlerClient.prepareUserOperation(parameters)
      )
    }
  }

  return {
    submitCalls: async (request) => {
      assertSliceKernelExecutionRequest({
        account,
        chainId: chain.id,
        request
      })
      if (
        beforeSubmitUserOperation &&
        (!bundlerClient.prepareUserOperation ||
          !bundlerClient.sendPreparedUserOperation)
      ) {
        throw toPreBroadcastExecutionError(
          new Error("Observed payments require prepared operation submission.")
        )
      }

      // Slice ID's paymaster is asked unless the request names its own: an
      // explicit request-scoped ERC-7677 service remains usable on every
      // provisioned chain.
      const sliceIdPaymasterUrl = getSliceWalletPaymasterUrl(chain.id)
      const requestedPaymasterUrl = request.paymasterUrl ?? sliceIdPaymasterUrl
      // While Slice ID's paymaster says it sponsors nothing on this chain,
      // the operation goes unsponsored at once.
      const scope = { account: account.address, chainId: chain.id }
      const sliceIdSponsorshipPaused =
        requestedPaymasterUrl !== undefined &&
        requestedPaymasterUrl === sliceIdPaymasterUrl &&
        isSliceIdSponsorshipPaused(requestedPaymasterUrl, Date.now(), scope)
      let paymasterUrl = sliceIdSponsorshipPaused
        ? undefined
        : requestedPaymasterUrl
      let paymaster =
        paymasterUrl === undefined
          ? undefined
          : createPaymasterClient({
              paymasterUrl,
              ...(paymasterUrl === sliceIdPaymasterUrl &&
              fetchSponsorshipRequest !== undefined
                ? { fetchSponsorshipRequest }
                : {})
            })
      let paymasterContext =
        sliceIdSponsorshipPaused || request.paymasterContext === undefined
          ? undefined
          : canonicalizePaymasterContext(request.paymasterContext)
      const refused = <Failure>(error: Failure) =>
        paymasterUrl !== undefined &&
        paymasterUrl === sliceIdPaymasterUrl &&
        noteSliceIdPaymasterRejection(error, paymasterUrl, scope)
      const accountPays = () => {
        paymasterUrl = undefined
        paymaster = undefined
        paymasterContext = undefined
      }
      // Only Slice ID's own paymaster is dropped: the account then pays. One
      // the caller names is never dropped.
      const dropsSliceIdSponsorship = <Failure>(error: Failure) => {
        if (paymasterUrl === undefined || paymasterUrl !== sliceIdPaymasterUrl)
          return false
        if (isSliceWalletPaymasterFailure(error, paymasterUrl))
          keepSliceIdSponsorshipPause(error, paymasterUrl)
        else if (!refused(error)) return false
        accountPays()
        return true
      }
      let userOperationHash: Hex
      if (
        bundlerClient.prepareUserOperation &&
        bundlerClient.sendPreparedUserOperation
      ) {
        let userOperation: UserOperation<"0.9">
        const prepareCalls = () =>
          prepare({
            account,
            calls: request.calls,
            ...(paymaster !== undefined ? { paymaster } : {}),
            ...(paymasterContext === undefined
              ? {}
              : { paymasterContext: paymasterContext.value })
          })
        try {
          userOperation = await prepareCalls().catch((error) => {
            if (!dropsSliceIdSponsorship(error)) throw error
            return prepareCalls()
          })
          userOperation.signature =
            await account.signUserOperation(userOperation)
        } catch (error) {
          const preparationError =
            error instanceof Error
              ? error
              : new Error("Kernel user operation preparation failed.")
          throw toPreBroadcastExecutionError(
            preparationError,
            getPreparationFallbackReason(
              preparationError,
              paymaster === undefined
            )
          )
        }

        const submit =
          bundlerClient.sendPreparedUserOperation.bind(bundlerClient)
        // The same calls at the same nonce: only one of them can ever run.
        const prepareAgain = async (original: UserOperation<"0.9">) => {
          const retried = await prepare({
            account,
            callData: original.callData,
            ...(original.factory === undefined
              ? {}
              : { factory: original.factory }),
            ...(original.factoryData === undefined
              ? {}
              : { factoryData: original.factoryData }),
            nonce: original.nonce,
            parameters: ["fees", "gas", "paymaster", "signature"],
            ...(paymaster !== undefined ? { paymaster } : {}),
            ...(paymasterContext === undefined
              ? {}
              : { paymasterContext: paymasterContext.value })
          }).catch((error) => {
            refused(error)
            throw error
          })
          retried.signature = await account.signUserOperation(retried)
          assertRetryPreservesProposal({ original, retried })
          return retried
        }
        // Whether a bundler refused this payment, with nothing of it pending,
        // because of Slice ID's paymaster.
        let sponsorRefused = false
        const submitSigned = async (userOperation: UserOperation<"0.9">) => {
          const proposalKey = getUserOperationProposalKey({
            ...(paymasterContext === undefined
              ? {}
              : { paymasterContextHash: paymasterContext.canonicalHash }),
            paymasterUrl,
            userOperation
          })
          const tracked = acceptedByProposal.get(proposalKey) ?? []
          const send = async (operation: UserOperation<"0.9">) => {
            try {
              return await submit(operation)
            } catch (error) {
              if (operation.paymaster !== undefined && refused(error))
                sponsorRefused = tracked.length === 0
              throw error
            }
          }
          if (beforeSubmitUserOperation) {
            const hash = await submitObservedUserOperation({
              account,
              beforeSubmitUserOperation,
              chainId: chain.id,
              sendPreparedUserOperation: send,
              userOperation
            })
            trackAccepted(proposalKey, hash, userOperation)
            return hash
          }
          try {
            const hash = await send(userOperation)
            trackAccepted(proposalKey, hash, userOperation)
            return hash
          } catch (error) {
            if (!(error instanceof Error)) throw error
            const retryReason = getSliceBundlerRetryReason(error)
            const mayRetry =
              retryReason === "fee_floor" ||
              (retryReason === "replacement_underpriced" && tracked.length > 0)
            if (!mayRetry) {
              // A refusal of a replacement leaves the earlier send pending.
              if (tracked.length > 0) throw error
              throw submissionError(error, userOperation)
            }

            let retriedUserOperation: UserOperation<"0.9">
            try {
              retriedUserOperation = await prepareAgain(userOperation)
            } catch (retryError) {
              if (tracked.length > 0) throw retryError
              throw toPreBroadcastExecutionError(
                retryError instanceof Error
                  ? retryError
                  : new Error("Kernel user operation repricing failed.")
              )
            }

            let hash: Hex
            try {
              hash = await send(retriedUserOperation)
            } catch (retryError) {
              if (retryError instanceof Error && tracked.length === 0)
                throw submissionError(retryError, retriedUserOperation)
              throw retryError
            }
            trackAccepted(proposalKey, hash, retriedUserOperation, tracked)
            return hash
          }
        }
        try {
          userOperationHash = await submitSigned(userOperation)
        } catch (error) {
          if (!sponsorRefused) throw error
          // The account pays instead: the key signs once more without asking,
          // within the fee allowance its co-signer and policy enforce.
          accountPays()
          let accountPaid: UserOperation<"0.9">
          try {
            accountPaid = await prepareAgain(userOperation)
          } catch (retryError) {
            const preparationError =
              retryError instanceof Error
                ? retryError
                : new Error("Kernel user operation preparation failed.")
            throw toPreBroadcastExecutionError(
              preparationError,
              getPreparationFallbackReason(preparationError, true),
              // The refused payment, for the observer that recorded it.
              error instanceof SliceAccountClientExecutionError &&
                error.userOperationHash !== undefined
                ? {
                    account: account.address,
                    userOperationHash: error.userOperationHash
                  }
                : undefined
            )
          }
          userOperationHash = await submitSigned(accountPaid)
        }
      } else {
        const sendCalls = () =>
          bundlerClient.sendUserOperation({
            account,
            calls: request.calls,
            ...(paymaster !== undefined ? { paymaster } : {}),
            ...(paymasterContext === undefined
              ? {}
              : { paymasterContext: paymasterContext.value })
          })
        userOperationHash = await sendCalls().catch((error) => {
          // A combined client cannot prove it was still preparing.
          if (refused(error))
            throw toPreBroadcastExecutionError(error, "bundler-rejected")
          if (!dropsSliceIdSponsorship(error)) throw error
          return sendCalls()
        })
      }
      try {
        onUserOperationEvent?.({
          account: account.address,
          type: "userOperationSubmitted",
          userOperationHash
        })
      } catch (error) {
        throw new SliceAccountClientExecutionError(
          error instanceof Error
            ? error.message
            : "Payment notification failed.",
          {
            ...(error instanceof Error ? { cause: error } : {}),
            account: account.address,
            userOperationHash,
            wasBroadcast: true
          }
        )
      }

      return { executionId: userOperationHash }
    },
    waitForExecutionReceipt: async ({ executionId }) => {
      const userOperationHash = executionId
      const receiptCandidates: readonly ReceiptCandidate[] =
        receiptCandidatesByHash.get(executionId) ?? [{ hash: executionId }]
      const { receipt, feeQuote } = await Promise.any(
        receiptCandidates.map(async ({ hash, feeQuote }) => ({
          feeQuote,
          receipt: await bundlerClient.waitForUserOperationReceipt({ hash })
        }))
      ).finally(() => {
        for (const candidate of receiptCandidates) delete candidate.feeQuote
      })

      // What the account paid for gas, where no paymaster paid it.
      const accountPaidFee =
        receipt.paymaster === undefined ||
        isAddressEqual(receipt.paymaster, zeroAddress)
          ? receipt.actualGasCost
          : 0n
      const mappedReceipt = {
        ...(accountPaidFee === 0n ? {} : { accountPaidFee }),
        ...(receipt.reason === undefined
          ? {}
          : { revertReason: receipt.reason }),
        success: receipt.success,
        transactionHash: receipt.receipt.transactionHash
      }
      onUserOperationEvent?.({
        account: account.address,
        ...mappedReceipt,
        type: "userOperationReceipt",
        userOperationHash
      })

      const feeValue = feeQuote
        ? Number(formatEther(accountPaidFee)) * feeQuote.price
        : 0
      return {
        ...mappedReceipt,
        ...(feeQuote && Number.isFinite(feeValue) && feeValue > 0
          ? {
              accountPaidFeeFiat: {
                currency: feeQuote.currency,
                value: feeValue
              }
            }
          : {}),
        receipt: receipt.receipt
      }
    }
  }
}
