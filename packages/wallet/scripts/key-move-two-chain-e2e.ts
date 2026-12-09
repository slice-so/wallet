#!/usr/bin/env bun

/**
 * An account created under r1 moves its passkey's leanSPHINCS key to the
 * development-only rehearsal profile's verifier (the stand-in SeedKernel
 * deploys), on two chains with one prompt: the passkey's PRF output gives
 * the key under each verifier's seed label, the old key signs the account
 * change (`kind: "key"`), each chain adds the new key and removes the old
 * one, and the new key then signs for the account while a message the old
 * key signed no longer verifies.
 */

import {
  bytesToHex,
  createPublicClient,
  createWalletClient,
  defineChain,
  type Hex,
  hashMessage,
  hexToBytes,
  http,
  isAddressEqual,
  parseAbi,
  parseErc6492Signature,
  parseEther,
  parseEventLogs
} from "viem"
import {
  entryPoint09Abi,
  toPackedUserOperation
} from "viem/account-abstraction"
import { privateKeyToAccount } from "viem/accounts"
import { getSliceWalletAccountTargetScope } from "../src/accountTarget"
import { applySliceWalletAccountTargetChange } from "../src/accountTargetCalls"
import { generateSliceWalletP256KeyPair } from "../src/p256"
import { readSliceWalletRoot } from "../src/protocol/authorization"
import {
  type SliceWalletAccountTarget,
  type SliceWalletAccountTargetUserOperation,
  sliceWalletEntryPoint
} from "../src/protocol/index"
import { deriveSliceWalletLeanSphincsSeed } from "../src/protocol/leanSphincsSigner"
import {
  encodeSliceWalletOwnerKey,
  getSliceWalletOwnerId,
  getSliceWalletOwnerVerifiers,
  isSliceWalletOwnerKeyUnder
} from "../src/protocol/ownerKey"
import { getTestLeanSphincsSigner } from "../src/protocol/test/testOwnerKey"
import type { SliceWalletOwnerVerifiers } from "../src/protocol/types/compositeKey"
import { readSliceWalletRootOperationsSignature } from "../src/protocol/weightedOperations"
import {
  getSliceWalletRootInstallHash,
  sliceWalletRootCreationSalt
} from "../src/protocol/weightedRoot"
import {
  createSliceWalletRelayNode,
  readSliceWalletRelayFees
} from "../src/relay/node"
import { getSliceWalletRelayQuote } from "../src/relay/quote"
import {
  createSliceWalletLocalRootSigner,
  createSliceWalletRegisteredKernelAccount
} from "../src/rootValidator"
import {
  getSliceWalletAccountChangeApproval,
  prepareSliceWalletAccountChange,
  signSliceWalletAccountChange
} from "../src/rotation/change"
import { getSliceWalletAccountCreation } from "../src/rotation/creation"
import { readSliceWalletAccountState } from "../src/rotation/state"
import { signTestOwnerApproval, testOwnerSigner } from "../src/test/testOwner"

// Anvil's first account funds the account and sends its operations to
// EntryPoint: it holds none of the account's keys.
const broadcaster = privateKeyToAccount(
  "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
)
const idOrigin = "https://id.slice.so"
const magicValue = "0x1626ba7e"
const isValidSignatureAbi = parseAbi([
  "function isValidSignature(bytes32 hash, bytes signature) view returns (bytes4)"
])

const fail = (message: string): never => {
  throw new Error(`Key move e2e: ${message}`)
}

// The runner starts both chains on ports the system assigns.
const urlArgument = (index: number) =>
  process.argv[index] ??
  fail("run scripts/run-wallet-two-chain-e2e.sh, which passes both RPC URLs.")

const connect = async (chainId: number, rpcUrl: string) => {
  const chain = defineChain({
    contracts: {
      multicall3: { address: "0xcA11bde05977b3631167028862bE2a173976CA11" }
    },
    id: chainId,
    name: `Slice key move Anvil ${chainId}`,
    nativeCurrency: { decimals: 18, name: "Ether", symbol: "ETH" },
    rpcUrls: { default: { http: [rpcUrl] } }
  })
  const client = createPublicClient({ chain, transport: http(rpcUrl) })
  if ((await client.getChainId()) !== chainId)
    fail(`the RPC for ${chainId} serves another chain.`)
  return {
    chainId,
    client,
    node: createSliceWalletRelayNode({ url: rpcUrl }),
    wallet: createWalletClient({
      account: broadcaster,
      chain,
      transport: http(rpcUrl)
    })
  }
}
type Chain = Awaited<ReturnType<typeof connect>>

const chains = [
  await connect(31_337, urlArgument(2)),
  await connect(10, urlArgument(3))
] as const

const r1 = getSliceWalletOwnerVerifiers("slice-kernel-v4-ep09-r1")
const rehearsal = getSliceWalletOwnerVerifiers("slice-kernel-v4-ep09-rehearsal")

// One passkey and the PRF output its prompts give, standing in for a
// device's: the owner's leanSPHINCS key under each verifier derives from it
// with that verifier's seed label.
const passkey = await generateSliceWalletP256KeyPair()
const prfOutput = crypto.getRandomValues(new Uint8Array(32))
const credentialIdHash: Hex = `0x${"c1".repeat(32)}`

/** The passkey's owner under `verifiers`: its key and both its signers. */
const ownerUnder = async (verifiers: SliceWalletOwnerVerifiers) => {
  const seed = await deriveSliceWalletLeanSphincsSeed(
    prfOutput,
    verifiers.leanSphincs
  )
  const signer = getTestLeanSphincsSigner()
  const leanSphincsKey = signer.publicKey(seed)
  const leanSphincs = bytesToHex(leanSphincsKey)
  const owner = {
    key: passkey.privateKey,
    leanSphincsKey: leanSphincs,
    publicKey: encodeSliceWalletOwnerKey({
      leanSphincs,
      passkey: passkey.publicKeyHex,
      verifiers
    }),
    signLeanSphincs: (message: Hex) =>
      bytesToHex(
        signer.sign({
          message: hexToBytes(message),
          publicKey: leanSphincsKey,
          seed
        })
      )
  }
  return { credential: { credentialIdHash, publicKey: owner.publicKey }, owner }
}
type Owner = Awaited<ReturnType<typeof ownerUnder>>

const before = await ownerUnder(r1)
const after = await ownerUnder(rehearsal)
if (
  !isSliceWalletOwnerKeyUnder(before.credential.publicKey, r1) ||
  !isSliceWalletOwnerKeyUnder(after.credential.publicKey, rehearsal) ||
  before.owner.leanSphincsKey === after.owner.leanSphincsKey
)
  fail("the passkey's keys aren't each under their verifiers.")

const creation = getSliceWalletAccountCreation({
  chainId: chains[0].chainId,
  credential: before.credential,
  index: 0n
})
const { account } = creation
const settings = { owners: [before.credential], recovery: null }
const installHash = getSliceWalletRootInstallHash({
  owners: [before.credential],
  salt: sliceWalletRootCreationSalt
})

/** The account on `chain`, signing as `owner`. */
const accountOf = (chain: Chain, { credential, owner }: Owner) =>
  createSliceWalletRegisteredKernelAccount({
    address: account,
    chainId: chain.chainId,
    client: chain.client,
    credential,
    rootSigner: createSliceWalletLocalRootSigner({
      chainId: chain.chainId,
      client: chain.client,
      publicKey: credential.publicKey,
      rootInstallHash: installHash,
      sign: testOwnerSigner(owner, idOrigin)
    })
  })

/** Whether the deployed account takes `signature`, out of any wrapper, for `message`. */
const verifies = async (chain: Chain, message: string, signature: Hex) => {
  const inner = parseErc6492Signature(signature).signature
  return (
    (await chain.client.readContract({
      abi: isValidSignatureAbi,
      address: account,
      args: [hashMessage(message), inner],
      functionName: "isValidSignature"
    })) === magicValue
  )
}

const ownersOn = async (chain: Chain) =>
  (
    await readSliceWalletRoot({
      account,
      chainId: chain.chainId,
      client: chain.client,
      owners: [before, after].map(({ credential }) =>
        getSliceWalletOwnerId(credential.publicKey)
      )
    })
  ).owners

/**
 * The account change of `kind: "key"`, which the old key signs once for
 * both chains: each chain's own operation, priced at the chain's quote, and
 * the copy, under one approval. Each chain's operation goes to EntryPoint
 * there, and must run.
 */
const moveKey = async (): Promise<SliceWalletAccountTarget> => {
  const next = applySliceWalletAccountTargetChange({
    account,
    change: { kind: "key", passkey: after.credential },
    creation: settings,
    current: null
  })
  const scope = getSliceWalletAccountTargetScope({
    passkeys: [before.credential, after.credential],
    target: next
  })
  const priced = await Promise.all(
    chains.map(async (chain) => {
      const fees = await readSliceWalletRelayFees(chain.node, chain.chainId)
      if (fees.status !== "priced") return fail("a chain can't be priced.")
      return {
        chainId: chain.chainId,
        quote:
          getSliceWalletRelayQuote({
            baseFeePerGas: fees.baseFeePerGas,
            chainId: chain.chainId,
            dataFeePerByteWei: 0n,
            maxPriorityFeePerGas: fees.tip
          }) ?? fail("a chain can't be quoted."),
        state: await readSliceWalletAccountState({
          account,
          chainId: chain.chainId,
          client: chain.client,
          scope
        })
      }
    })
  )
  const prepared = prepareSliceWalletAccountChange({
    chains: priced,
    creation: { ...settings, call: creation },
    previous: settings,
    signer: before.credential,
    target: next
  })
  if (prepared.operations.length !== chains.length)
    fail(`a chain has no operation: ${JSON.stringify(prepared.skipped)}.`)
  const operations: {
    chainId: number | null
    userOperation: SliceWalletAccountTargetUserOperation
  }[] = [
    ...prepared.operations,
    { chainId: null, userOperation: prepared.copy }
  ]
  const approval = getSliceWalletAccountChangeApproval({
    installHash,
    operations
  })
  const signed = signSliceWalletAccountChange({
    // The old key's two signatures, from one prompt.
    approval: await signTestOwnerApproval({
      hash: approval.hash,
      origin: idOrigin,
      owner: before.owner
    }),
    operations,
    proofs: approval.proofs,
    proposals: approval.proposals,
    root: approval.root
  })
  const approvals = new Set(
    signed.map(
      ({ userOperation }) =>
        readSliceWalletRootOperationsSignature(userOperation.signature)
          ?.approvals ?? fail("an operation isn't signed under one approval.")
    )
  )
  if (approvals.size !== 1) fail(`the move took ${approvals.size} prompts.`)
  for (const chain of chains) {
    const own = signed.find(({ chainId }) => chainId === chain.chainId)
    if (own === undefined) return fail("a chain's operation went missing.")
    const receipt = await chain.client.waitForTransactionReceipt({
      hash: await chain.wallet.writeContract({
        abi: entryPoint09Abi,
        address: sliceWalletEntryPoint.address,
        args: [
          [toPackedUserOperation({ ...own.userOperation })],
          broadcaster.address
        ],
        functionName: "handleOps",
        gas: 4_000_000n
      })
    })
    const [event] = parseEventLogs({
      abi: entryPoint09Abi,
      eventName: "UserOperationEvent",
      logs: receipt.logs
    })
    if (event === undefined || !event.args.success)
      fail(`the move didn't run on chain ${chain.chainId}.`)
  }
  return next
}

// 1. The account has no code on either chain, and ETH to pay its change.
for (const chain of chains) {
  if ((await chain.client.getCode({ address: account })) !== undefined)
    fail(`the account has code on chain ${chain.chainId} already.`)
  if (
    (await chain.client.getCode({ address: rehearsal.leanSphincs })) ===
    undefined
  )
    fail(`chain ${chain.chainId} has no stand-in leanSPHINCS verifier.`)
  await chain.client.waitForTransactionReceipt({
    hash: await chain.wallet.sendTransaction({
      to: account,
      value: parseEther("0.05")
    })
  })
}

// 2. The old key signs a message on each chain before the move.
const message = "Signed under r1's leanSPHINCS verifier"
const signedBefore = new Map<number, Hex>()
for (const chain of chains)
  signedBefore.set(
    chain.chainId,
    await (await accountOf(chain, before)).signMessage({ message })
  )

// 3. The move, one prompt of the old key for both chains, deploying the
//    account under r1 where it has no code.
const target = await moveKey()
if (
  target.owners.length !== 1 ||
  target.owners[0]?.publicKey !== after.credential.publicKey ||
  target.removed[0]?.publicKey !== before.credential.publicKey
)
  fail("the target doesn't name the new key and remove the old one.")

// 4. Each chain holds the new key alone; it signs, the old key's message
//    no longer verifies.
for (const chain of chains) {
  const owners = await ownersOn(chain)
  if (
    owners.length !== 1 ||
    !isAddressEqual(
      owners[0] ?? "0x",
      getSliceWalletOwnerId(after.credential.publicKey)
    )
  )
    fail(`chain ${chain.chainId} doesn't hold the new key alone.`)
  const old = signedBefore.get(chain.chainId) ?? fail("a signature is missing.")
  if (await verifies(chain, message, old))
    fail(`the old key's message still verifies on ${chain.chainId}.`)
  const signed = await (await accountOf(chain, after)).signMessage({ message })
  if (!(await verifies(chain, message, signed)))
    fail(`the moved key's message doesn't verify on ${chain.chainId}.`)
  const stale = await (await accountOf(chain, before)).signMessage({ message })
  if (await verifies(chain, message, stale))
    fail(`the old key still signs on ${chain.chainId}.`)
}
console.log(
  `Key move e2e: an account created under r1 moved its passkey to the stand-in leanSPHINCS verifier ${rehearsal.leanSphincs} on both chains with one prompt; the moved key signs, the old one no longer does.`
)
