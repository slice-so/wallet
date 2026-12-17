import {
  type BundlerRpcSchema,
  type Chain,
  type Client,
  type EIP1193Parameters,
  type EIP1193RequestOptions,
  type Hash,
  type Hex,
  hexToBigInt,
  http,
  type JsonRpcAccount,
  type LocalAccount,
  type Transport
} from "viem"
import {
  type BundlerActions,
  type BundlerClient,
  createBundlerClient,
  type SmartAccount,
  sendUserOperation,
  type UserOperation
} from "viem/account-abstraction"
import { createDefaultSliceKernelPasskeyPaymasterClient } from "../execution/kernelPasskey/clients"
import { getSliceBundlerAdmissionRejectionReason } from "../execution/utils/bundlerRejection"
import { withSliceWalletSessionKeyGas } from "../execution/utils/sessionKeyGas"
import { normalizeSliceWalletUserOperation } from "../protocol/execution/utils/normalizeUserOperation"
import { isPaymasterAdmissionError } from "../protocol/execution/utils/paymasterRejection"
import {
  noteSliceIdPaymasterRejection,
  SliceIdSponsorshipRefusedError,
  withSliceIdSponsorship
} from "../protocol/execution/utils/sliceIdSponsorship"
import { createSliceWalletUserOperationFees } from "../protocol/execution/utils/userOperationFees"
import { SliceWalletPrefundError } from "../protocol/prefundError"
import type { SliceWalletRequestPaymasterService } from "../types/bundler"

type SliceWalletBundlerClient = BundlerClient<
  Transport,
  Chain,
  SmartAccount,
  Client<
    Transport,
    Chain | undefined,
    JsonRpcAccount | LocalAccount | undefined
  >
>

// The return type is written out so declarations name viem's client types
// instead of expanding every bundler action.
export const createSliceWalletAccountBundler = ({
  account,
  accountPaysFees = false,
  bundlerUrl,
  chain,
  client,
  defaultPaymasterUrl,
  fetchSponsorshipRequest,
  paymasterService,
  signsAgain = false,
  transportForUrl = http
}: {
  account: SmartAccount
  /**
   * Whether the account pays the network fees an app's own paymaster doesn't:
   * a grant whose fees allow it. The app's paymaster is then dropped where it
   * fails, as Slice ID's is.
   */
  accountPaysFees?: boolean
  bundlerUrl: string
  chain: Chain
  client: Client<
    Transport,
    Chain | undefined,
    JsonRpcAccount | LocalAccount | undefined
  >
  defaultPaymasterUrl?: string
  fetchSponsorshipRequest?: (request: Request) => Promise<Response>
  paymasterService?: SliceWalletRequestPaymasterService
  /**
   * Whether a send whose paymaster a bundler refuses after the signature is
   * signed once more, at its nonce, for the account to pay: an app's send,
   * which a grant's key signs within its fee allowance and the passkey signs
   * in Slice ID's window, where the fee shows. Off where the caller shows
   * the fee itself first.
   */
  signsAgain?: boolean
  transportForUrl?: (url: string) => Transport
}): Client<
  Transport,
  Chain,
  SmartAccount,
  BundlerRpcSchema,
  {
    prepareUserOperation: (
      parameters: Parameters<
        SliceWalletBundlerClient["prepareUserOperation"]
      >[0]
    ) => Promise<UserOperation<"0.9">>
    sendUserOperation: (
      parameters: Parameters<SliceWalletBundlerClient["sendUserOperation"]>[0]
    ) => Promise<Hash>
  } & BundlerActions<SmartAccount>
> => {
  if (account.entryPoint.version !== "0.9")
    throw new Error("Slice wallet preparation requires EntryPoint 0.9.")
  // Slice ID's own paymaster, when the request names none of its own.
  const sliceIdPaymasterUrl =
    paymasterService?.url === undefined ? defaultPaymasterUrl : undefined
  // The bundler's own suggested fees (`createSliceWalletUserOperationFees`).
  const userOperation = createSliceWalletUserOperationFees(client)
  const unsponsored = createBundlerClient({
    account,
    chain,
    client,
    transport: withSliceWalletSessionKeyGas(transportForUrl(bundlerUrl)),
    userOperation
  })
  const paymasterUrl = paymasterService?.url ?? sliceIdPaymasterUrl
  const bundler =
    paymasterUrl === undefined
      ? unsponsored
      : createBundlerClient({
          account,
          chain,
          client,
          paymaster: createDefaultSliceKernelPasskeyPaymasterClient({
            paymasterUrl,
            ...(paymasterUrl === sliceIdPaymasterUrl &&
            fetchSponsorshipRequest !== undefined
              ? { fetchSponsorshipRequest }
              : { transport: transportForUrl(paymasterUrl) })
          }),
          ...(paymasterService?.context === undefined
            ? {}
            : { paymasterContext: paymasterService.context.value }),
          transport: withSliceWalletSessionKeyGas(transportForUrl(bundlerUrl)),
          userOperation
        })
  const mayDrop = paymasterService?.url === undefined || accountPaysFees
  const scope = (address: SmartAccount["address"]) => ({
    account: address,
    chainId: chain.id
  })
  const rethrow = (error: Error): never => {
    if (sliceIdPaymasterUrl !== undefined && isPaymasterAdmissionError(error))
      throw new SliceIdSponsorshipRefusedError({ cause: error })
    if (getSliceBundlerAdmissionRejectionReason(error) === "unfunded")
      throw new SliceWalletPrefundError(chain, { cause: error })
    throw error
  }
  // Both separately signed operations and viem's combined action submit here.
  // A signed refusal leaves the paymaster out of the next preparation.
  const requestWith = (onPaymasterRefusal?: (nonce: Hex) => void) =>
    (async (
      args: EIP1193Parameters<BundlerRpcSchema>,
      options?: EIP1193RequestOptions
    ) => {
      if (args.method !== "eth_sendUserOperation" || !mayDrop)
        return bundler.request(args, options)
      try {
        return await bundler.request(args, { ...options, retryCount: 0 })
      } catch (error) {
        const [operation] = args.params
        if (
          operation.paymaster !== undefined &&
          paymasterUrl !== undefined &&
          noteSliceIdPaymasterRejection(
            error,
            paymasterUrl,
            scope(operation.sender)
          )
        )
          onPaymasterRefusal?.(operation.nonce)
        throw error
      }
    }) as typeof bundler.request
  const request = requestWith()
  const prepareUserOperation = async (
    parameters: Parameters<SliceWalletBundlerClient["prepareUserOperation"]>[0]
  ) => {
    const prepare = (target: SliceWalletBundlerClient) =>
      target.prepareUserOperation(parameters)
    const operation = mayDrop
      ? await withSliceIdSponsorship(
          paymasterUrl,
          (url) =>
            url === undefined
              ? prepare(unsponsored).catch(rethrow)
              : prepare(bundler),
          { preparation: scope(parameters.account?.address ?? account.address) }
        )
      : await prepare(bundler)
    return normalizeSliceWalletUserOperation(operation as UserOperation<"0.9">)
  }
  const prepared = bundler.extend(() => ({ prepareUserOperation }))
  return {
    ...prepared.extend(() => ({
      sendUserOperation: async (
        parameters: Parameters<SliceWalletBundlerClient["sendUserOperation"]>[0]
      ) => {
        let refusedNonce: Hex | undefined
        // viem decodes RPC failures before they become wallet errors.
        const client = {
          ...prepared,
          request: requestWith((nonce) => {
            refusedNonce = nonce
          })
        }
        return sendUserOperation(client, parameters)
          .catch((error) => {
            if (
              !signsAgain ||
              refusedNonce === undefined ||
              parameters.signature !== undefined
            )
              throw error
            // At the refused operation's nonce, only one of them can run.
            return sendUserOperation(client, {
              ...parameters,
              nonce: hexToBigInt(refusedNonce)
            } as typeof parameters)
          })
          .catch(rethrow)
      }
    })),
    request: ((
      args: EIP1193Parameters<BundlerRpcSchema>,
      options?: EIP1193RequestOptions
    ) =>
      args.method === "eth_sendUserOperation" && mayDrop
        ? request(args, options).catch(rethrow)
        : request(args, options)) as typeof bundler.request
  }
}
