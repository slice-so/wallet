import { type Address, isAddressEqual } from "viem"
import { entryPoint06Address } from "viem/account-abstraction"
import { getSliceWalletUserOperationGasExposure } from "../../executionSafety"
import {
  createJsonRpcError,
  createSliceProxyResponse as createProxyResponse,
  createSliceSlicerAddressResolver,
  isAcceptedSliceUserOperation,
  isAddressString,
  isSupportedSliceAcceptedPaymentTokensRequest,
  parseSlicePaymasterRequest,
  readUpstreamJsonRpcError,
  slicePaymasterAcceptedPaymentTokensMethod,
  sliceUserOperationPolicyDescription
} from "../../protocol/execution"
import type {
  JsonValue,
  SliceAcceptedSenderCode,
  SliceJsonRpcId,
  SlicePaymasterMethod,
  SlicePaymasterRequest,
  SlicePaymasterSponsorshipRequest,
  SliceSenderAccountFetch,
  SliceUpstreamJsonRpcError,
  SliceUserOperation,
  SliceUserOperationPolicyFetch
} from "../../protocol/types"

type SlicePaymasterConfig = {
  acceptUserOperation?: (input: {
    chainId: string | number
    entryPoint: Address
    userOperation: SliceUserOperation
  }) => boolean | Promise<boolean>
  acceptedSenderCode?: readonly SliceAcceptedSenderCode[]
  acceptedChainIds?: readonly number[]
  acceptedTokenApprovalSpenders?: readonly Address[]
  allowAcceptedPaymentTokens?: boolean
  eip7702DelegateAllowlist?: readonly Address[]
  fetchSenderAccount?: SliceSenderAccountFetch
  maximumCostWei?: bigint
  paymasterRpcUrl?: string
  requireVerifiedSender?: boolean
}

type PaymasterFetch = SliceUserOperationPolicyFetch
type SlicePaymasterUpstreamErrorEvent = {
  error: SliceUpstreamJsonRpcError
  id?: SliceJsonRpcId
  method: SlicePaymasterMethod
}
type SlicePaymasterUpstreamErrorHandler = (
  event: SlicePaymasterUpstreamErrorEvent
) => void

type HandleSlicePaymasterRequestOptions = SlicePaymasterConfig & {
  fetchPaymaster?: PaymasterFetch
  /**
   * Sponsors calls to targets the Slice API recognizes as slicers, asking it
   * through this fetch. Without it, such calls are not sponsored.
   */
  fetchSlicer?: PaymasterFetch
  onUpstreamError?: SlicePaymasterUpstreamErrorHandler
}

export const slicePaymasterApiPath = "/api/paymaster"
export const slicePaymasterPolicyDescription = [
  "The Slice paymaster proxy accepts only ERC-7677 JSON-RPC paymaster requests for Base EntryPoint v0.6, v0.7, v0.8, or v0.9.",
  sliceUserOperationPolicyDescription
].join(" ")

const getStringConfigValue = (value: string | undefined) => {
  const trimmed = value?.trim()
  return trimmed ? trimmed : null
}

export const parseSlicePaymasterAddressList = (value: string | undefined) => {
  const rawAddresses = getStringConfigValue(value)
  if (!rawAddresses) return []

  const addresses: Address[] = []
  for (const rawAddress of rawAddresses.split(",")) {
    const address = rawAddress.trim()
    if (!address) continue
    if (isAddressString(address)) addresses.push(address)
  }

  return addresses
}

export const getSlicePaymasterRpcUrl = (value: string | undefined) => {
  const configured = getStringConfigValue(value)
  if (configured === null) return null
  const url = new URL(configured)
  const localHttp =
    url.protocol === "http:" &&
    (url.hostname === "localhost" || url.hostname === "127.0.0.1")
  if (
    (url.protocol !== "https:" && !localHttp) ||
    url.username !== "" ||
    url.password !== "" ||
    url.hash !== ""
  ) {
    throw new Error("Slice paymaster RPC URL is not permitted.")
  }
  return url.toString()
}

export const getSlicePaymasterApiUrl = (origin: string | URL) =>
  new URL(slicePaymasterApiPath, origin).toString()

const isSponsorableSlicePaymasterRequest = async (
  request: SlicePaymasterSponsorshipRequest,
  {
    acceptedSenderCode,
    acceptedChainIds,
    acceptedTokenApprovalSpenders,
    acceptUserOperation,
    eip7702DelegateAllowlist,
    fetchSenderAccount,
    fetchSlicer,
    requireVerifiedSender
  }: Pick<
    SlicePaymasterConfig,
    | "acceptedSenderCode"
    | "acceptedChainIds"
    | "acceptedTokenApprovalSpenders"
    | "acceptUserOperation"
    | "eip7702DelegateAllowlist"
    | "fetchSenderAccount"
    | "requireVerifiedSender"
  > & {
    fetchSlicer?: PaymasterFetch
  }
) => {
  const [userOperation, entryPoint, chainId] = request.params
  if (
    acceptUserOperation !== undefined &&
    !(await acceptUserOperation({ chainId, entryPoint, userOperation }))
  ) {
    return false
  }
  return isAcceptedSliceUserOperation({
    ...(acceptedSenderCode === undefined ? {} : { acceptedSenderCode }),
    ...(acceptedChainIds === undefined ? {} : { acceptedChainIds }),
    ...(acceptedTokenApprovalSpenders === undefined
      ? {}
      : { acceptedTokenApprovalSpenders }),
    chainId,
    eip7702DelegateAllowlist,
    entryPoint,
    ...(fetchSenderAccount === undefined ? {} : { fetchSenderAccount }),
    ...(fetchSlicer === undefined
      ? {}
      : { isSlicerAddress: createSliceSlicerAddressResolver({ fetchSlicer }) }),
    ...(requireVerifiedSender === undefined ? {} : { requireVerifiedSender }),
    userOperation
  })
}

const forwardPaymasterRequest = async ({
  fetchPaymaster,
  onUpstreamError,
  paymasterRequest,
  paymasterRpcUrl
}: {
  fetchPaymaster: PaymasterFetch
  onUpstreamError?: SlicePaymasterUpstreamErrorHandler
  paymasterRequest: SlicePaymasterRequest
  paymasterRpcUrl: string
}) => {
  const response = await fetchPaymaster(paymasterRpcUrl, {
    body: JSON.stringify(paymasterRequest.raw),
    headers: { "content-type": "application/json" },
    method: "POST"
  })
  const upstreamError = await readUpstreamJsonRpcError(response)
  if (upstreamError) {
    onUpstreamError?.({
      error: upstreamError,
      id: paymasterRequest.id,
      method: paymasterRequest.method
    })
  }

  return createProxyResponse(response)
}

const withinPaymasterLimit = (
  { method, params: [operation, entryPoint] }: SlicePaymasterSponsorshipRequest,
  maximumCostWei: bigint
) => {
  const stub = method === "pm_getPaymasterStubData"
  const quantity = (value: JsonValue | undefined, optional = stub) => {
    if (optional && (value === undefined || value === null)) return 0n
    return typeof value === "string" && /^0x[0-9a-f]{1,64}$/.test(value)
      ? BigInt(value)
      : null
  }
  const callGasLimit = quantity(operation.callGasLimit)
  const preVerificationGas = quantity(operation.preVerificationGas)
  const verificationGasLimit = quantity(operation.verificationGasLimit)
  const maxFeePerGas = quantity(operation.maxFeePerGas)
  const paymasterVerificationGasLimit = quantity(
    operation.paymasterVerificationGasLimit,
    true
  )
  const paymasterPostOpGasLimit = quantity(
    operation.paymasterPostOpGasLimit,
    true
  )
  if (
    callGasLimit === null ||
    preVerificationGas === null ||
    verificationGasLimit === null ||
    maxFeePerGas === null ||
    paymasterVerificationGasLimit === null ||
    paymasterPostOpGasLimit === null
  )
    return false

  const legacy = isAddressEqual(entryPoint, entryPoint06Address)
  const { maxPrefundWei } = getSliceWalletUserOperationGasExposure({
    callGasLimit,
    preVerificationGas,
    maxFeePerGas,
    // EntryPoint 0.6 reserves three verification limits for sponsored operations.
    verificationGasLimit: legacy
      ? 3n * verificationGasLimit
      : verificationGasLimit,
    paymasterVerificationGasLimit: legacy ? 0n : paymasterVerificationGasLimit,
    paymasterPostOpGasLimit: legacy ? 0n : paymasterPostOpGasLimit
  })
  return maxPrefundWei <= maximumCostWei
}

export const handleSlicePaymasterRequest = async (
  request: Request,
  {
    acceptedSenderCode,
    acceptedChainIds,
    acceptedTokenApprovalSpenders,
    acceptUserOperation,
    allowAcceptedPaymentTokens = true,
    eip7702DelegateAllowlist = [],
    fetchPaymaster = fetch,
    fetchSenderAccount,
    fetchSlicer,
    maximumCostWei,
    onUpstreamError,
    paymasterRpcUrl: paymasterRpcUrlOverride,
    requireVerifiedSender
  }: HandleSlicePaymasterRequestOptions
) => {
  let body: JsonValue
  try {
    const limit = 64 * 1024
    const tooLarge = () =>
      Response.json(
        createJsonRpcError({
          code: -32600,
          message: "Wallet RPC request is too large"
        }),
        { status: 413 }
      )
    if (Number(request.headers.get("content-length")) > limit) return tooLarge()
    const reader = request.body?.getReader()
    if (!reader) throw new Error("Missing request body")
    const bytes = new Uint8Array(limit)
    let length = 0
    try {
      while (true) {
        const { done, value } = await reader.read()
        if (done) break
        if (length + value.byteLength > limit) {
          void reader.cancel().catch(() => {})
          return tooLarge()
        }
        bytes.set(value, length)
        length += value.byteLength
      }
    } finally {
      reader.releaseLock()
    }
    body = JSON.parse(
      new TextDecoder().decode(bytes.subarray(0, length))
    ) as JsonValue
  } catch {
    return Response.json(
      createJsonRpcError({ code: -32700, message: "Parse error" }),
      { status: 400 }
    )
  }

  const paymasterRequest = parseSlicePaymasterRequest(body)
  if (!paymasterRequest) {
    return Response.json(
      createJsonRpcError({
        code: -32600,
        message: "Invalid JSON-RPC paymaster request"
      }),
      { status: 400 }
    )
  }

  const paymasterRpcUrl = getSlicePaymasterRpcUrl(paymasterRpcUrlOverride)
  if (!paymasterRpcUrl) {
    return Response.json(
      createJsonRpcError({
        code: -32603,
        id: paymasterRequest.id,
        message: "Paymaster is not configured"
      }),
      { status: 500 }
    )
  }

  if (paymasterRequest.method === slicePaymasterAcceptedPaymentTokensMethod) {
    if (
      !allowAcceptedPaymentTokens ||
      !isSupportedSliceAcceptedPaymentTokensRequest(paymasterRequest)
    ) {
      return Response.json(
        createJsonRpcError({
          code: -32000,
          id: paymasterRequest.id,
          message: "Unsupported accepted payment tokens request"
        }),
        { status: 403 }
      )
    }

    return forwardPaymasterRequest({
      fetchPaymaster,
      onUpstreamError,
      paymasterRequest,
      paymasterRpcUrl
    })
  }

  if (
    maximumCostWei !== undefined &&
    !withinPaymasterLimit(paymasterRequest, maximumCostWei)
  ) {
    return Response.json(
      createJsonRpcError({
        code: -32000,
        id: paymasterRequest.id,
        message: "This operation costs more than Slice sponsors"
      }),
      { status: 403 }
    )
  }

  if (
    !(await isSponsorableSlicePaymasterRequest(paymasterRequest, {
      ...(acceptedSenderCode === undefined ? {} : { acceptedSenderCode }),
      ...(acceptedChainIds === undefined ? {} : { acceptedChainIds }),
      ...(acceptedTokenApprovalSpenders === undefined
        ? {}
        : { acceptedTokenApprovalSpenders }),
      ...(acceptUserOperation === undefined ? {} : { acceptUserOperation }),
      eip7702DelegateAllowlist,
      ...(fetchSenderAccount === undefined ? {} : { fetchSenderAccount }),
      ...(fetchSlicer === undefined ? {} : { fetchSlicer }),
      ...(requireVerifiedSender === undefined ? {} : { requireVerifiedSender })
    }))
  ) {
    return Response.json(
      createJsonRpcError({
        code: -32000,
        id: paymasterRequest.id,
        message: "Not a sponsorable Slice operation"
      }),
      { status: 403 }
    )
  }

  return forwardPaymasterRequest({
    fetchPaymaster,
    onUpstreamError,
    paymasterRequest,
    paymasterRpcUrl
  })
}
