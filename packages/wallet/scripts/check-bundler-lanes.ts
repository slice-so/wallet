#!/usr/bin/env bun

/**
 * Which bundler lanes take which operations of an owner signing with its
 * passkey and its leanSPHINCS key, before the leanSPHINCS verifier is
 * deployed: each operation is estimated (`eth_estimateUserOperationGas`)
 * through each lane of each chain, with LeanSphincsAdapter's code at the
 * deployment profile's address and the leanSPHINCS verifier's at its own as
 * state overrides, and the sender's balance raised so its prefund decides
 * nothing. It sends nothing.
 *
 * The operations, by the canary owner (`lib/canaryWebAuthn.ts`):
 * - `creation`: the account's first root operation, which deploys it, where
 *   the canary account has no code;
 * - `root`: a root operation of the account, where it has code;
 * - `checkout`: a checkout key's first payment, in enable mode: the root's
 *   approval of the key's install, and the key's stub, whose leanSPHINCS
 *   session key no account installs (with the account's deployment where it
 *   has no code).
 * Account changes and recovery stops go through Slice's relayer, which
 * bounds them itself (`sliceWalletRelayLimits`).
 *
 *   bun run lanes:check [--chain <id>]... [--profile <id>] [--verifier <file>]
 *   bun run lanes:check --local [--rpc-url <url> --bundler-url <url>]
 *   bun run lanes:check:local
 *
 * Lanes: Alchemy (`SLICEGLOBAL_INTERNAL_ALCHEMY_ID`, which also reads the
 * chain) and Openfort (`ID_REGISTRY_OPENFORT_PUBLISHABLE_KEY`), from the
 * environment only; a lane without its key is skipped. `--local` checks the
 * local chain and its bundler instead, at the development manifest's
 * addresses or the URLs given; `lanes:check:local` runs it on a chain and a
 * bundler of its own (`run-bundler-lanes-local.sh`). The adapter's code is the contracts'
 * build (`forge build` in packages/contracts/wallet) unless `--verifier`
 * names a Forge artifact or a file of runtime code in hex; the leanSPHINCS
 * verifier's is what its pinned init code makes
 * (`deployments/outside-verifiers.json`).
 */

import { parseArgs } from "node:util"
import { getProductsModuleAddress } from "@slicekit/abi/deployments"
import {
  type Address,
  createPublicClient,
  decodeFunctionData,
  encodeFunctionData,
  erc20Abi,
  type Hex,
  hashTypedData,
  http,
  isHex,
  keccak256,
  size,
  toHex
} from "viem"
import {
  formatUserOperationRequest,
  toWebAuthnAccount,
  type UserOperation
} from "viem/account-abstraction"
import { getAlchemyRpcUrl } from "../../../scripts/lib/alchemyRpc"
import { createSliceWalletKernelAccount } from "../src/account"
import {
  getSliceWalletChainManifest,
  sliceWalletDevelopmentChainIds,
  sliceWalletSupportedChainIds
} from "../src/protocol/chains"
import { createSliceCheckoutPolicyDescriptor } from "../src/protocol/execution/commerce/policies"
import { kernelAccountAbi } from "../src/protocol/kernel/abi"
import {
  resolveSliceWalletDeployment,
  sliceWalletCurrentDeploymentProfileId
} from "../src/protocol/kernel/deploymentProfiles"
import { getKernelPermissionNonceKey } from "../src/protocol/kernel/nonce"
import {
  encodeKernelEnableSignature,
  encodeKernelPermissionSignature
} from "../src/protocol/kernel/permission"
import { buildKernelInstallTypedData } from "../src/protocol/kernel/typedData"
import { encodeSliceWalletOwnerKey } from "../src/protocol/ownerKey"
import { encodeSliceWalletCheckoutPermissionInstallCall } from "../src/protocol/permission"
import { getWalletPermissionId } from "../src/protocol/policy"
import {
  generateSliceWalletSessionKey,
  getSliceWalletCosignedSessionStubSignature
} from "../src/protocol/sessionKey"
import { getSliceWalletRelayOperationSize } from "../src/relay/batch"
import { sliceWalletRelayLimits } from "../src/relay/limits"
import {
  createSliceWalletLocalRootSigner,
  getSliceWalletRootDummySignature,
  toSliceWalletPasskeyAssertion
} from "../src/rootValidator"
import { getSliceWalletRootVerificationGas } from "../src/rotation/estimate"
import {
  canaryCredential,
  canaryGetFn,
  canaryLeanSphincs,
  canaryRpId
} from "./lib/canaryWebAuthn"
import { installSanitizedScriptFailureHandlers } from "./lib/scriptFailure"

installSanitizedScriptFailureHandlers()

/** The calls' recipient: an address without code, which every call reaches. */
const recipient = "0x0000000000000000000000000000000000008128" satisfies Address
/**
 * Stands in for Slice's co-signer in the checkout key's install: the key's
 * stub is refused before its co-signature is read.
 */
const coSignerStandIn =
  "0x000000000000000000000000000000000000c051" satisfies Address
const callGasLimit = 100_000n

const { values } = parseArgs({
  options: {
    "bundler-url": { type: "string" },
    chain: { multiple: true, type: "string" },
    local: { type: "boolean" },
    profile: { type: "string" },
    "rpc-url": { type: "string" },
    verifier: { type: "string" }
  },
  strict: true
})
const profile = values.profile ?? sliceWalletCurrentDeploymentProfileId
const chainIds =
  values.local === true
    ? [...sliceWalletDevelopmentChainIds]
    : (values.chain?.map(Number) ?? [...sliceWalletSupportedChainIds])
if (chainIds.some((chainId) => !Number.isSafeInteger(chainId) || chainId < 1))
  throw new Error("Pass each --chain as a positive integer chain id.")
const alchemyId = process.env.SLICEGLOBAL_INTERNAL_ALCHEMY_ID || undefined
const openfortKey =
  process.env.ID_REGISTRY_OPENFORT_PUBLISHABLE_KEY || undefined
if (values.local !== true && alchemyId === undefined)
  throw new Error("SLICEGLOBAL_INTERNAL_ALCHEMY_ID is required to read chains.")

/** The adapter's runtime code: a Forge artifact's, or a file of hex. */
const readVerifierCode = async (): Promise<Hex> => {
  const text = (
    await Bun.file(
      values.verifier ??
        new URL(
          "../../contracts/wallet/out/LeanSphincsAdapter.sol/LeanSphincsAdapter.json",
          import.meta.url
        )
    ).text()
  ).trim()
  if (isHex(text) && size(text) > 0) return text
  const artifact = JSON.parse(text) as {
    deployedBytecode?: { object?: string }
  }
  const code = artifact.deployedBytecode?.object
  if (code === undefined || !isHex(code) || size(code) === 0)
    throw new Error("The verifier file holds no runtime code.")
  return code
}
const verifierCode = await readVerifierCode()
/** The leanSPHINCS verifier the adapter calls: its pinned init code. */
const leanSphincsVerifierRelease = (
  (await Bun.file(
    new URL(
      "../../contracts/wallet/deployments/outside-verifiers.json",
      import.meta.url
    )
  ).json()) as {
    contracts: { init_code: Hex; key: string; runtime_code_hash: Hex }[]
  }
).contracts.find(({ key }) => key === "leanSphincsVerifier")
if (leanSphincsVerifierRelease === undefined)
  throw new Error("outside-verifiers.json names no leanSPHINCS verifier.")

type Lane =
  | { headers: Record<string, string>; name: string; url: string }
  | { name: string; skipped: string }

const lanesOf = (chainId: number): Lane[] =>
  values.local === true
    ? [
        {
          headers: {},
          name: "local",
          url:
            values["bundler-url"] ??
            getSliceWalletChainManifest(chainId).defaultTransports.bundlerUrl
        }
      ]
    : [
        alchemyId === undefined
          ? { name: "alchemy", skipped: "no SLICEGLOBAL_INTERNAL_ALCHEMY_ID" }
          : {
              headers: {},
              name: "alchemy",
              url: getAlchemyRpcUrl(chainId, alchemyId)
            },
        openfortKey === undefined
          ? {
              name: "openfort",
              skipped: "no ID_REGISTRY_OPENFORT_PUBLISHABLE_KEY"
            }
          : {
              headers: { authorization: `Bearer ${openfortKey}` },
              name: "openfort",
              url: `https://api.openfort.io/rpc/${chainId}`
            }
      ]

type Estimate =
  | {
      callGasLimit: string
      preVerificationGas: string
      status: "accepted"
      verificationGasLimit: string
    }
  | { reason: string; status: "refused" | "skipped" }

type RpcAnswer = {
  error?: { message?: string }
  result?: Record<string, string>
}

/** A lane's answer, its URLs (and the key in Alchemy's) left out. */
const estimate = async (
  lane: Lane,
  operation: UserOperation<"0.9">,
  entryPoint: Address,
  stateOverride: Record<Address, { balance?: Hex; code?: Hex }>
): Promise<Estimate> => {
  if ("skipped" in lane) return { reason: lane.skipped, status: "skipped" }
  const redact = (text: string) =>
    text.replace(/https?:\/\/\S+/g, "<url>").slice(0, 300)
  try {
    const response = await fetch(lane.url, {
      body: JSON.stringify({
        id: 1,
        jsonrpc: "2.0",
        method: "eth_estimateUserOperationGas",
        params: [
          formatUserOperationRequest(operation),
          entryPoint,
          stateOverride
        ]
      }),
      headers: { "content-type": "application/json", ...lane.headers },
      method: "POST"
    })
    const answer = (await response.json()) as RpcAnswer
    const result = answer.result
    if (
      result?.callGasLimit === undefined ||
      result.preVerificationGas === undefined ||
      result.verificationGasLimit === undefined
    )
      return {
        reason: redact(answer.error?.message ?? `HTTP ${response.status}`),
        status: "refused"
      }
    const gas = (value: string) => BigInt(value).toString()
    return {
      callGasLimit: gas(result.callGasLimit),
      preVerificationGas: gas(result.preVerificationGas),
      status: "accepted",
      verificationGasLimit: gas(result.verificationGasLimit)
    }
  } catch (error) {
    return {
      reason: redact(error instanceof Error ? error.message : String(error)),
      status: "refused"
    }
  }
}

/** `preVerificationGas` as the relay prices an operation of these bytes. */
const preVerificationGasOf = (operation: UserOperation<"0.9">) =>
  sliceWalletRelayLimits.preVerificationGas.fixedGas +
  sliceWalletRelayLimits.preVerificationGas.perByteGas *
    BigInt(getSliceWalletRelayOperationSize(operation))

const owner = toWebAuthnAccount({
  credential: canaryCredential,
  getFn: canaryGetFn,
  rpId: canaryRpId
})

const checkChain = async (chainId: number) => {
  const manifest = getSliceWalletChainManifest(chainId)
  const client = createPublicClient({
    chain: manifest.chain,
    transport: http(
      values.local === true || alchemyId === undefined
        ? (values["rpc-url"] ?? manifest.defaultTransports.rpcUrl)
        : getAlchemyRpcUrl(chainId, alchemyId)
    )
  })
  const deployment = resolveSliceWalletDeployment({
    chainId,
    factoryVersion: profile
  })
  const account = await createSliceWalletKernelAccount({
    chainId,
    client,
    credential: canaryCredential,
    factoryVersion: profile,
    getFn: canaryGetFn,
    leanSphincs: canaryLeanSphincs,
    rpId: canaryRpId
  })
  const code = await client.getCode({ address: account.address })
  const deployed = code !== undefined && code !== "0x"
  const creation = deployed ? {} : await account.getFactoryArgs()
  const fees = await client.estimateFeesPerGas()
  const base = {
    ...creation,
    maxFeePerGas: fees.maxFeePerGas,
    maxPriorityFeePerGas: fees.maxPriorityFeePerGas,
    sender: account.address
  }

  // The root's operation, signed by both keys.
  const rootUnsigned = {
    ...base,
    callData: await account.encodeCalls([
      { data: "0x", to: recipient, value: 0n }
    ]),
    callGasLimit,
    nonce: await account.getNonce(),
    preVerificationGas: 0n,
    signature: getSliceWalletRootDummySignature(chainId),
    verificationGasLimit: getSliceWalletRootVerificationGas({
      chainId,
      creation: deployed ? null : []
    })
  } satisfies UserOperation<"0.9">
  rootUnsigned.preVerificationGas = preVerificationGasOf(rootUnsigned)
  const root = {
    ...rootUnsigned,
    signature: await account.signUserOperation({ ...rootUnsigned, chainId })
  }

  // A checkout key's first payment: Slice Products' approval of a token.
  const { publicKey, signerId } = await generateSliceWalletSessionKey()
  const expiresAt = Math.floor(Date.now() / 1000) + 3600
  const policy = createSliceCheckoutPolicyDescriptor({
    account: account.address,
    chainId,
    expiresAt
  })
  const permissionId = getWalletPermissionId(policy, signerId)
  const install = decodeFunctionData({
    abi: kernelAccountAbi,
    data: encodeSliceWalletCheckoutPermissionInstallCall({
      account: account.address,
      chainId,
      // A held grant's commitment to its terms, which its install carries.
      checkout: { termsHash: keccak256(toHex("lane check")), termsVersion: 1 },
      coSignerAddress: coSignerStandIn,
      expiresAt,
      grantKind: "checkout",
      permissionId,
      policy,
      publicKey,
      signerId
    }).data
  })
  if (
    install.functionName !== "installModule" ||
    typeof install.args[0] === "bigint"
  )
    throw new Error("The checkout key's install is not Kernel's installModule.")
  const packages = install.args[0]
  const typedData = buildKernelInstallTypedData({
    account: account.address,
    chainId,
    nonce: 0n,
    packages
  })
  const rootSigner = createSliceWalletLocalRootSigner({
    chainId,
    client,
    factoryVersion: profile,
    publicKey: encodeSliceWalletOwnerKey({
      leanSphincs: canaryLeanSphincs.publicKey,
      passkey: canaryCredential.publicKey
    }),
    sign: async (challenge) => {
      const [signed, leanSphincsSignature] = await Promise.all([
        owner.sign({ hash: challenge }),
        canaryLeanSphincs.sign(challenge)
      ])
      return {
        assertion: toSliceWalletPasskeyAssertion(signed),
        leanSphincsSignature
      }
    }
  })
  const checkoutUnsigned = {
    ...base,
    callData: await account.encodeCalls([
      {
        data: encodeFunctionData({
          abi: erc20Abi,
          args: [getProductsModuleAddress(chainId), 0n],
          functionName: "approve"
        }),
        to: recipient,
        value: 0n
      }
    ]),
    callGasLimit,
    nonce: getKernelPermissionNonceKey({ enable: true, permissionId }) << 64n,
    preVerificationGas: 0n,
    signature: encodeKernelEnableSignature({
      enableSignature: await rootSigner(
        hashTypedData(typedData),
        "typed_data",
        {
          purpose: "typed_data",
          typedData
        }
      ),
      installNonce: 0n,
      packages,
      userOperationSignature: encodeKernelPermissionSignature({
        policySignatures: packages.slice(0, -1).map(() => "0x"),
        signerSignature: getSliceWalletCosignedSessionStubSignature()
      })
    }),
    verificationGasLimit: sliceWalletRelayLimits.operation.verificationGasLimit
  } satisfies UserOperation<"0.9">
  const checkout = {
    ...checkoutUnsigned,
    preVerificationGas: preVerificationGasOf(checkoutUnsigned)
  }

  // The verifier's runtime: what its init code returns, run on the chain.
  const { data: leanSphincsVerifierCode } = await client.call({
    data: leanSphincsVerifierRelease.init_code
  })
  if (
    leanSphincsVerifierCode === undefined ||
    keccak256(leanSphincsVerifierCode) !==
      leanSphincsVerifierRelease.runtime_code_hash
  )
    throw new Error("The leanSPHINCS verifier's init code made other code.")
  const stateOverride = {
    [deployment.profile.addresses.leanSphincsAdapter]: { code: verifierCode },
    [manifest.contracts.leanSphincsVerifier.address]: {
      code: leanSphincsVerifierCode
    },
    [account.address]: { balance: toHex(10n ** 18n) }
  }
  const lanes = lanesOf(chainId)
  const operations = await Promise.all(
    (
      [
        [deployed ? "root" : "creation", root],
        ["checkout", checkout]
      ] as const
    ).map(async ([kind, operation]) => ({
      bytes: getSliceWalletRelayOperationSize(operation),
      kind,
      lanes: Object.fromEntries(
        await Promise.all(
          lanes.map(
            async (lane) =>
              [
                lane.name,
                await estimate(
                  lane,
                  operation,
                  deployment.entryPoint.address,
                  stateOverride
                )
              ] as const
          )
        )
      )
    }))
  )
  return { account: account.address, chainId, deployed, operations }
}

const results = []
for (const chainId of chainIds) results.push(await checkChain(chainId))
console.log(JSON.stringify({ profile, results }, null, 2))
