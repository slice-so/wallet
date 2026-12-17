#!/usr/bin/env bun

/**
 * A recovery phrase's recovery from the chains alone, on two chains with
 * Slice's Kernel v4 contracts: the account, its guardians and its creation
 * are read from the logs WeightedSigner and WeightedValidator wrote as it
 * was deployed on one chain, the runtime sets it up on the other from that
 * creation, and the phrase recovers it on both.
 *
 *   bun --conditions=development scripts/recovery-phrase-two-chain-e2e.ts <rpcA> <rpcB>
 *
 * Both RPCs serve Anvil seeded by SeedKernel, with chain ids 10 and 8453.
 */

import {
  type Address,
  createPublicClient,
  createTestClient,
  createWalletClient,
  defineChain,
  http,
  nonceManager,
  zeroAddress
} from "viem"
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts"
import { readSliceWalletRoot } from "../src/protocol/authorization"
import {
  buildRecoveryPermissionInitConfig,
  createSliceWalletRecoveryKeyGuardians,
  sliceRecoveryTimelockDelaySec
} from "../src/protocol/index"
import { resolveSliceWalletDeployment } from "../src/protocol/kernel"
import { getSliceWalletOwnerId } from "../src/protocol/ownerKey"
import { getTestLeanSphincsSigner } from "../src/protocol/test/testOwnerKey"
import { isSliceWalletRootOwner } from "../src/protocol/weightedRoot"
import { createSliceWalletRecoveryCodeSigner } from "../src/recoveryCodeKeys"
import {
  createSliceWalletRecoveryPhrase,
  deriveSliceWalletRecoveryPhraseSeed
} from "../src/recoveryPhrase"
import { unlockSliceWalletRecoveryPhrase } from "../src/recoveryRuntime/unlock"
import { getSliceWalletAccountCreation } from "../src/rotation/creation"
import { createTestOwner, testOwnerSigner } from "../src/test/testOwner"

const fail = (message: string): never => {
  throw new Error(`Recovery phrase e2e: ${message}`)
}

const chains = ([10, 8453] as const).map((chainId, index) => {
  const rpcUrl =
    process.argv[index + 2] ??
    fail(
      "run scripts/run-rotation-two-chain-e2e.sh, which passes both RPC URLs."
    )
  const chain = defineChain({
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
    test: createTestClient({ chain, mode: "anvil", transport: http(rpcUrl) }),
    transport: http(rpcUrl)
  }
})
const [optimism, base] = chains
if (optimism === undefined || base === undefined) fail("two chains are needed.")

const payer = privateKeyToAccount(generatePrivateKey(), { nonceManager })
const deployer = privateKeyToAccount(generatePrivateKey())
for (const { chainId, client, test } of chains) {
  if ((await client.getChainId()) !== chainId)
    fail(`the RPC for ${chainId} serves another chain.`)
  for (const { address } of [payer, deployer])
    await test.setBalance({ address, value: 10n ** 19n })
}

const phrase = createSliceWalletRecoveryPhrase()
const leanSphincs = getTestLeanSphincsSigner()
const { leanSphincsKey } = await createSliceWalletRecoveryCodeSigner({
  leanSphincs,
  recoverySeed: await deriveSliceWalletRecoveryPhraseSeed(phrase, 0)
})
const { initConfig } = await buildRecoveryPermissionInitConfig({
  chainId: 10,
  recoveryGuardians: createSliceWalletRecoveryKeyGuardians({
    leanSphincs: leanSphincsKey
  })
})
const lost = await createTestOwner()
const creation = getSliceWalletAccountCreation({
  chainId: 10,
  credential: {
    credentialIdHash: `0x${"11".repeat(32)}`,
    publicKey: lost.publicKey
  },
  index: 0n,
  initConfig
})
// The account lives on chain 10 only.
await optimism?.client.waitForTransactionReceipt({
  hash: await createWalletClient({
    account: deployer,
    chain: optimism.chain,
    transport: optimism.transport
  }).sendTransaction({ data: creation.factoryData, to: creation.factory })
})

const replacement = await createTestOwner()
const replacementId = Buffer.from("e2e-phrase-replacement").toString(
  "base64url"
)
const values = new Map<string, string>()
const { unlocked, unread } = await unlockSliceWalletRecoveryPhrase({
  allowedChainIds: chains.map(({ chainId }) => chainId),
  authorizations: {
    chainId: 10,
    invalidationCall: { data: "0x", to: zeroAddress, value: 0n },
    readEpoch: async () => 0
  },
  connect: (chainId) => ({
    ...(chains.find((chain) => chain.chainId === chainId) ??
      fail(`no chain ${chainId}`)),
    batchFetch: async () => []
  }),
  // The manifests record the live chains' deployments; these two have been
  // seeded since their first block.
  contracts: (chainId) => {
    const { weightedSigner, weightedValidator } = resolveSliceWalletDeployment({
      chainId
    }).manifest.contracts
    return {
      weightedSigner: { ...weightedSigner, deploymentBlock: 0 },
      weightedValidator: { ...weightedValidator, deploymentBlock: 0 }
    }
  },
  createReplacementCredential: async () => ({
    id: replacementId,
    publicKey: replacement.publicKey
  }),
  leanSphincs,
  payer,
  phrase,
  signOwner: () => testOwnerSigner(replacement, "http://localhost"),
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
if (unread.length > 0) fail(`chains ${unread.join()} answered no log query.`)
if (
  unlocked === null ||
  unlocked.accounts.length !== 1 ||
  unlocked.defaultAccount.account !== creation.account
)
  throw fail("the phrase's account wasn't found in the logs.")
console.log("✓ the words alone found the account in chain 10's logs")

const runtime = await unlocked.activate()
await runtime.propose()
if ((await base?.client.getCode({ address: creation.account })) === undefined)
  fail("the account wasn't set up on Base from its deployment on chain 10.")
for (const { test } of chains) {
  await test.increaseTime({ seconds: sliceRecoveryTimelockDelaySec + 10 })
  await test.mine({ blocks: 1 })
}
await runtime.execute()
const holds = async (account: Address, publicKey: `0x${string}`) =>
  Promise.all(
    chains.map(async ({ chainId, client }) => {
      const { owners } = await readSliceWalletRoot({
        account,
        chainId,
        client,
        owners: [getSliceWalletOwnerId(publicKey)]
      })
      return isSliceWalletRootOwner({ owners, publicKey })
    })
  )
if (!(await holds(creation.account, replacement.publicKey)).every(Boolean))
  fail("the replacement passkey isn't the root on both chains.")
if ((await holds(creation.account, lost.publicKey)).some(Boolean))
  fail("the lost passkey is still an owner.")
console.log(
  "✓ the phrase recovered it on both chains, set up on Base from the creation chain 10's transaction carried"
)
