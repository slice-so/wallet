#!/usr/bin/env bun

/**
 * A guardian recovery and the recovered passkey's first change on two
 * chains with Slice's Kernel v4 contracts and Slice's wallet modules:
 *
 *   bun --conditions=development scripts/recovery-eviction-two-chain-e2e.ts <rpcA> <rpcB>
 *
 * Both RPCs serve Anvil seeded by SeedKernel, with chain ids 10 and 8453.
 *
 * 1. The account, created by a passkey with a recovery key as its one
 *    guardian, is deployed on both chains. Its root links a parent account
 *    (ParentExecutor), and installs a grant-signing permission
 *    (GrantSignaturePolicy) and an app's key under WeightedSigner that
 *    Slice ID has no record of, there, in one operation it signs once.
 * 2. The recovery key recovers the account on both chains: the recovered
 *    passkey is the root's only owner, and the link and the permissions
 *    stay, since a recovery replaces the root alone.
 * 3. The recovered passkey's first change (it adds a passkey and removes
 *    the lost one) also uninstalls them, the unrecorded permission first
 *    as Slice ID orders them, in the same operation on each chain, signed
 *    with one approval: neither chain holds any of them after it.
 */

import { parentExecutorAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  createPublicClient,
  createTestClient,
  createWalletClient,
  defineChain,
  encodeAbiParameters,
  type Hex,
  http,
  keccak256,
  nonceManager,
  pad,
  parseEventLogs,
  stringToHex,
  zeroAddress
} from "viem"
import {
  entryPoint09Abi,
  entryPoint09Address,
  toPackedUserOperation
} from "viem/account-abstraction"
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts"
import {
  getSliceWalletAccountEvictions,
  withSliceWalletAccountEvictionScope
} from "../src/accountEviction"
import { getSliceWalletAccountTargetScope } from "../src/accountTarget"
import { readSliceWalletRoot } from "../src/protocol/authorization"
import {
  buildRecoveryPermissionInitConfig,
  createSliceWalletRecoveryKeyGuardians,
  encodeSliceWalletAppGrantSignerData,
  encodeSliceWalletSessionSigner,
  getSliceWalletChainPolicy,
  parseSliceWalletAccountTarget,
  sliceRecoveryTimelockDelaySec,
  sliceWalletKernelAddresses,
  sliceWalletLeanSphincsKeyBytes,
  sliceWalletLeanSphincsVerifiers
} from "../src/protocol/index"
import {
  encodeKernelInstallPackagesCall,
  getKernelEntryPointNonce,
  getKernelPermissionInstalls,
  getKernelReplayableRootNonceKey,
  kernelModuleType,
  sliceWalletCurrentDeploymentProfileId
} from "../src/protocol/kernel"
import { getSliceWalletOwnerId } from "../src/protocol/ownerKey"
import { getTestLeanSphincsSigner } from "../src/protocol/test/testOwnerKey"
import {
  getSliceWalletRootApprovalHash,
  getSliceWalletRootInstallHash,
  isSliceWalletRootOwner,
  sliceWalletRootCreationSalt
} from "../src/protocol/weightedRoot"
import { encodeSliceWalletRecoveryCode } from "../src/recoveryCode"
import {
  createSliceWalletRecoveryCodeSigner,
  createSliceWalletRecoverySeed
} from "../src/recoveryCodeKeys"
import { createSliceWalletRecoveryRuntime } from "../src/recoveryRuntime/runtime"
import { getSliceWalletRelayQuote } from "../src/relay/quote"
import { getSliceWalletRelayCreation } from "../src/relay/scope"
import {
  getSliceWalletAccountChangeApproval,
  prepareSliceWalletAccountChange,
  signSliceWalletAccountChange
} from "../src/rotation/change"
import { getSliceWalletAccountCreation } from "../src/rotation/creation"
import {
  encodeSliceWalletChangeCallData,
  prepareSliceWalletReplayableOperation,
  toSliceWalletReplayableViemUserOperation
} from "../src/rotation/operation"
import { createSliceWalletEoaRotationPayer } from "../src/rotation/payers"
import { readSliceWalletAccountState } from "../src/rotation/state"
import { getSliceWalletGrantRoot } from "../src/serviceAccount"
import {
  createTestOwner,
  signTestOwnerApproval,
  testOwnerSigner
} from "../src/test/testOwner"
import type { SliceWalletReplayableUserOperation } from "../src/types/rotation"

const fail = (message: string): never => {
  throw new Error(`Recovery eviction e2e: ${message}`)
}

const origin = "http://localhost"
const rpcUrlArgument = (index: number) =>
  process.argv[index] ?? fail(`the RPC URL of chain ${index - 1} is missing.`)
const chains = [
  { chainId: 10, rpcUrl: rpcUrlArgument(2) },
  { chainId: 8453, rpcUrl: rpcUrlArgument(3) }
].map(({ chainId, rpcUrl }) => {
  const chain = defineChain({
    // The recovery runtime reads each chain through Multicall3.
    contracts: {
      multicall3: { address: "0xcA11bde05977b3631167028862bE2a173976CA11" }
    },
    id: chainId,
    name: chainId === 10 ? "OP Mainnet" : "Base",
    nativeCurrency: { decimals: 18, name: "Ether", symbol: "ETH" },
    rpcUrls: { default: { http: [rpcUrl] } }
  })
  return {
    chain,
    chainId,
    client: createPublicClient({ chain, transport: http(rpcUrl) }),
    rpcUrl,
    test: createTestClient({ chain, mode: "anvil", transport: http(rpcUrl) })
  }
})
type Chain = (typeof chains)[number]
for (const { chainId, client } of chains)
  if ((await client.getChainId()) !== chainId)
    fail(`the RPC for ${chainId} serves another chain.`)
const chainIds = chains.map(({ chainId }) => chainId)

/** Pays every transaction: deployments, `handleOps` and the recovery's. */
const payer = privateKeyToAccount(generatePrivateKey(), { nonceManager })
for (const { test } of chains)
  await test.setBalance({ address: payer.address, value: 10n ** 19n })
const walletOf = ({ chain, rpcUrl }: Chain) =>
  createWalletClient({ account: payer, chain, transport: http(rpcUrl) })
const submit = async (
  chain: Chain,
  userOperation: SliceWalletReplayableUserOperation
) => {
  const paid = await createSliceWalletEoaRotationPayer({
    account,
    chainId: chain.chainId,
    client: chain.client,
    walletClient: walletOf(chain)
  }).submit(userOperation)
  if (!paid.success) fail(`an operation reverted on ${chain.chainId}.`)
}
/**
 * Sends an account change's operation to EntryPoint as the relayer does,
 * the account paying its prefund from its own ETH, and fails unless it ran.
 */
const handleOps = async (
  chain: Chain,
  userOperation: SliceWalletReplayableUserOperation
) => {
  const { request } = await chain.client.simulateContract({
    abi: entryPoint09Abi,
    account: payer,
    address: entryPoint09Address,
    args: [
      [
        toPackedUserOperation(
          toSliceWalletReplayableViemUserOperation(userOperation)
        )
      ],
      payer.address
    ],
    functionName: "handleOps",
    gas: 7_000_000n
  })
  const receipt = await chain.client.waitForTransactionReceipt({
    hash: await walletOf(chain).writeContract(request)
  })
  const [ran] = parseEventLogs({
    abi: entryPoint09Abi,
    eventName: "UserOperationEvent",
    logs: receipt.logs
  })
  if (ran?.args.success !== true)
    fail(`the change's operation reverted on ${chain.chainId}.`)
}

// 1. The account, with a recovery key as its one guardian.
const leanSphincs = getTestLeanSphincsSigner()
const recoverySeed = createSliceWalletRecoverySeed()
const recoveryKey = await createSliceWalletRecoveryCodeSigner({
  leanSphincs,
  recoverySeed
})
const recoveryGuardians = createSliceWalletRecoveryKeyGuardians({
  leanSphincs: recoveryKey.leanSphincsKey
})
const rootKey = await createTestOwner()
const credentialOf = (publicKey: Hex, label: string) => ({
  credentialIdHash: keccak256(stringToHex(label)),
  publicKey
})
const rootCredential = credentialOf(rootKey.publicKey, "root")
const row = {
  accountIndex: 0,
  ...rootCredential,
  factoryVersion: sliceWalletCurrentDeploymentProfileId,
  recoveryGuardians
}
const { account } = getSliceWalletAccountCreation({
  chainId: 10,
  credential: rootCredential,
  index: 0n,
  initConfig: (
    await buildRecoveryPermissionInitConfig({ chainId: 10, recoveryGuardians })
  ).initConfig
})
const created =
  (await getSliceWalletRelayCreation({
    account,
    chainId: 10,
    credentials: [row]
  })) ?? fail("the passkey's row doesn't derive the account.")
const recoveryMethod = created.recovery ?? fail("the account has no recovery.")
for (const chain of chains)
  await chain.client.waitForTransactionReceipt({
    hash: await walletOf(chain).sendTransaction({
      data: created.call.factoryData,
      to: created.call.factory
    })
  })

const parentExecutorOn = (chainId: number) =>
  getSliceWalletChainPolicy(chainId).contracts.parentExecutor.address
const parent: Address = "0x000000000000000000000000000000000000bEEF"
const grant = getSliceWalletGrantRoot({
  audienceScopes: [{ audience: "https://app.example", scopes: ["base"] }],
  limits: {
    maxRemainingDelegations: 0,
    maxRequestValiditySeconds: 60,
    maxSessionSeconds: 3_600
  },
  signer: encodeSliceWalletSessionSigner(
    pad(keccak256(stringToHex("a grant key")), {
      dir: "right",
      size: sliceWalletLeanSphincsKeyBytes
    }),
    sliceWalletLeanSphincsVerifiers[0] ?? fail("no leanSPHINCS verifier.")
  )
})
const grantId = grant.id.toLowerCase() as Hex
/**
 * An app's key the root installs without Slice ID, which the registry holds
 * no app grant of: a leanSPHINCS key under WeightedSigner, valid for a time.
 */
const unrecordedId: Hex = "0x7e57a001"
const unrecordedInstalls = getKernelPermissionInstalls({
  id: unrecordedId,
  policies: [
    {
      address: sliceWalletKernelAddresses.timestampPolicy,
      data: encodeAbiParameters(
        [{ type: "uint48" }, { type: "uint48" }],
        [0, 281474976710655]
      ),
      kind: "timestamp"
    }
  ],
  signer: {
    address: sliceWalletKernelAddresses.weightedSigner,
    data: encodeSliceWalletAppGrantSignerData(
      encodeSliceWalletSessionSigner(
        pad(keccak256(stringToHex("an app key")), {
          dir: "right",
          size: sliceWalletLeanSphincsKeyBytes
        }),
        sliceWalletLeanSphincsVerifiers[0] ?? fail("no leanSPHINCS verifier.")
      )
    )
  }
})
/** Slice ID's order: the unrecorded permissions, then the grant-signing ones. */
const evictedIds = [unrecordedId, grantId]

/** Whether each chain holds the parent's link and the two permissions. */
const heldOn = async (chain: Chain) => {
  const state = await readSliceWalletAccountState({
    account,
    chainId: chain.chainId,
    client: chain.client,
    scope: {
      executors: [parentExecutorOn(chain.chainId)],
      guardians: [],
      keys: [],
      owners: [],
      permissionIds: evictedIds,
      proposals: []
    }
  })
  const linked = (state.executors ?? []).length > 0
  const parentRead = await chain.client.readContract({
    abi: parentExecutorAbi,
    address: parentExecutorOn(chain.chainId),
    args: [account],
    functionName: "parent"
  })
  if (linked !== (parentRead.toLowerCase() === parent.toLowerCase()))
    fail(`Kernel and ParentExecutor disagree on ${chain.chainId}.`)
  return {
    granted: state.permissions.get(grantId)?.installed ?? false,
    linked,
    unrecorded: state.permissions.get(unrecordedId)?.installed ?? false
  }
}
const expectHeld = async (expected: boolean, when: string) => {
  for (const chain of chains) {
    const { granted, linked, unrecorded } = await heldOn(chain)
    if (granted !== expected || linked !== expected || unrecorded !== expected)
      fail(
        `${when}, chain ${chain.chainId} holds the link: ${linked}, the grant-signing permission: ${granted}, the unrecorded one: ${unrecorded}.`
      )
  }
}

// The root, the passkey alone, installs both on both chains with one
// signature: each chain stands at the same root nonce and install hash.
{
  const installHash = getSliceWalletRootInstallHash({
    owners: [{ publicKey: rootKey.publicKey }],
    salt: sliceWalletRootCreationSalt
  })
  const [nonce, ...others] = await Promise.all(
    chains.map(({ client }) =>
      getKernelEntryPointNonce({
        account,
        client,
        key: getKernelReplayableRootNonceKey()
      })
    )
  )
  if (nonce === undefined || others.some((other) => other !== nonce))
    fail("the chains stand at different root nonces.")
  const prepared = prepareSliceWalletReplayableOperation({
    account,
    callData: encodeSliceWalletChangeCallData([
      {
        data: encodeKernelInstallPackagesCall([
          {
            internalData: "0x",
            module: parentExecutorOn(10),
            moduleData: encodeAbiParameters(
              [{ type: "address" }, { type: "uint256" }],
              [parent, 0n]
            ),
            moduleType: kernelModuleType.executor
          },
          ...grant.installs,
          ...unrecordedInstalls
        ]),
        to: account,
        value: 0n
      }
    ]),
    chainIds,
    gas: {
      callGasLimit: 2_000_000n,
      maxFeePerGas: 0n,
      maxPriorityFeePerGas: 0n,
      preVerificationGas: 300_000n,
      verificationGasLimit: 2_000_000n
    },
    nonce: nonce as bigint
  })
  const signed = {
    ...prepared.userOperation,
    signature: await signTestOwnerApproval({
      hash: getSliceWalletRootApprovalHash({
        chainId: 10,
        hash: prepared.hash,
        installHash,
        nonce: prepared.userOperation.nonce,
        validator: sliceWalletKernelAddresses.weightedValidator
      }),
      origin,
      owner: rootKey
    })
  }
  for (const chain of chains) await submit(chain, signed)
  await expectHeld(true, "after the root's install")
  console.log(
    "✓ the root linked a parent account and installed a grant-signing permission and an unrecorded app key on both chains"
  )
}

// 2. The recovery key recovers the account on both chains.
const replacements: Awaited<ReturnType<typeof createTestOwner>>[] = []
const replacementIdOf = (index: number) =>
  Buffer.from(`e2e-recovered-${index + 1}`).toString("base64url")
const values = new Map<string, string>()
const runtime = await createSliceWalletRecoveryRuntime({
  authorizations: {
    chainId: 10,
    invalidationCall: { data: "0x", to: zeroAddress, value: 0n },
    readEpoch: async () => 0
  },
  connect: (chainId) => {
    const target =
      chains.find((chain) => chain.chainId === chainId) ??
      fail(`no chain ${chainId}`)
    return {
      batchFetch: async () => [],
      chain: target.chain,
      transport: http(target.rpcUrl)
    }
  },
  createReplacementCredential: async () => {
    const key = await createTestOwner()
    replacements.push(key)
    return {
      id: replacementIdOf(replacements.length - 1),
      publicKey: key.publicKey
    }
  },
  signOwner: (credentialId) => {
    const owner =
      replacements.find(
        (_, index) => replacementIdOf(index) === credentialId
      ) ?? fail(`no passkey ${credentialId}.`)
    return testOwnerSigner(owner, origin)
  },
  source: {
    allowedChainIds: chainIds,
    kind: "code",
    leanSphincs,
    payer,
    recoveryCode: encodeSliceWalletRecoveryCode({
      account,
      accountIndex: 0,
      chainId: 10,
      credentialIdHash: rootCredential.credentialIdHash,
      credentialPublicKey: rootCredential.publicKey,
      recoveryGuardians,
      recoverySeed
    })
  },
  storage: {
    clear: () => values.clear(),
    getItem: (key) => values.get(key) ?? null,
    get length() {
      return values.size
    },
    key: (index) => [...values.keys()][index] ?? null,
    removeItem: (key) => {
      values.delete(key)
    },
    setItem: (key, value) => {
      values.set(key, value)
    }
  },
  walletChainId: 8453
})
await runtime.propose()
for (const { test } of chains) {
  await test.increaseTime({ seconds: sliceRecoveryTimelockDelaySec + 60 })
  await test.mine({ blocks: 1 })
}
await runtime.execute()
const recovered = replacements.at(-1) ?? fail("no recovered passkey.")
const recoveredCredential = credentialOf(recovered.publicKey, "recovered")
/** The root's install hash on each chain, and whether it holds `publicKey`. */
const rootsOf = (publicKey: Hex) =>
  Promise.all(
    chains.map(async ({ chainId, client }) => {
      const root = await readSliceWalletRoot({
        account,
        chainId,
        client,
        owners: [getSliceWalletOwnerId(publicKey)]
      })
      return {
        holds: isSliceWalletRootOwner({ owners: root.owners, publicKey }),
        installHash: root.installHash
      }
    })
  )
const afterRecovery = await rootsOf(recovered.publicKey)
if (afterRecovery.some(({ holds }) => !holds))
  fail("the recovered passkey isn't the root on both chains.")
if ((await rootsOf(rootKey.publicKey)).some(({ holds }) => holds))
  fail("the lost passkey still holds the root.")
await expectHeld(true, "after the recovery")
console.log(
  "✓ recovered by the recovery key on both chains: the link and the permissions stay"
)

// 3. The recovered passkey's first change: it adds a passkey and removes
// the lost one, and takes the link and the permission off with it.
{
  const installHash =
    afterRecovery[0]?.installHash ?? fail("no install hash after recovery.")
  if (afterRecovery.some((root) => root.installHash !== installHash))
    fail("the chains hold different roots after the recovery.")
  const phone = await createTestOwner()
  const phoneCredential = credentialOf(phone.publicKey, "phone")
  const creation = { owners: created.owners, recovery: created.recovery }
  const target = parseSliceWalletAccountTarget({
    account,
    owners: [recoveredCredential, phoneCredential],
    recovery: creation.recovery,
    removed: [{ ...rootCredential, version: 1 }],
    version: 1
  })
  const scope = withSliceWalletAccountEvictionScope(
    getSliceWalletAccountTargetScope({
      passkeys: [rootCredential, recoveredCredential, phoneCredential],
      recoveryMethods: [recoveryMethod],
      target
    }),
    { account, chainIds, permissionIds: evictedIds }
  )
  const priced = await Promise.all(
    chains.map(async (chain) => {
      const state = await readSliceWalletAccountState({
        account,
        chainId: chain.chainId,
        client: chain.client,
        scope
      })
      const evictions = getSliceWalletAccountEvictions({
        account,
        chainId: chain.chainId,
        permissionIds: evictedIds,
        state
      })
      const evicted = evictions.map((eviction) =>
        eviction.kind === "permission" ? eviction.permissionId : eviction.kind
      )
      if (evicted.join(",") !== ["parent", ...evictedIds].join(","))
        fail(
          `chain ${chain.chainId} evicts ${evicted.join(", ")}, not the link and the two permissions.`
        )
      const { baseFeePerGas } = await chain.client.getBlock()
      return {
        chainId: chain.chainId,
        evictions,
        quote:
          getSliceWalletRelayQuote({
            baseFeePerGas: baseFeePerGas ?? 1n,
            chainId: chain.chainId,
            dataFeePerByteWei: 0n,
            maxPriorityFeePerGas: 1n
          }) ?? fail(`chain ${chain.chainId} can't be quoted.`),
        state
      }
    })
  )
  const prepared = prepareSliceWalletAccountChange({
    chains: priced,
    creation: { ...creation, call: created.call },
    previous: creation,
    recoveryMethods: [recoveryMethod],
    signer: recoveredCredential,
    target
  })
  if (prepared.skipped.length > 0 || prepared.operations.length !== 2)
    fail(`a chain got no operation: ${JSON.stringify(prepared.skipped)}`)
  const operations = [
    ...prepared.operations,
    { chainId: null, userOperation: prepared.copy }
  ]
  const approval = getSliceWalletAccountChangeApproval({
    installHash,
    operations
  })
  const signed = signSliceWalletAccountChange({
    approval: await signTestOwnerApproval({
      hash: approval.hash,
      origin,
      owner: recovered
    }),
    operations,
    proofs: approval.proofs,
    proposals: approval.proposals,
    root: approval.root
  })
  for (const chain of chains) {
    await chain.test.setBalance({ address: account, value: 10n ** 18n })
    await handleOps(
      chain,
      (
        signed.find(({ chainId }) => chainId === chain.chainId) ??
        fail(`no operation for ${chain.chainId}.`)
      ).userOperation
    )
  }
  const after = await rootsOf(phone.publicKey)
  if (after.some(({ holds }) => !holds))
    fail("the added passkey isn't an owner on both chains.")
  await expectHeld(false, "after the recovered passkey's first change")
  console.log(
    "✓ the recovered passkey's first change took the link and the two permissions off both chains, in its one operation there"
  )
}
