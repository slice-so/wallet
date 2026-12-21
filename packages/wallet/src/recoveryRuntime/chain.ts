import {
  type Address,
  createPublicClient,
  createWalletClient,
  formatEther,
  type Hex,
  isAddressEqual,
  type LocalAccount,
  size
} from "viem"
import { entryPoint09Address } from "viem/account-abstraction"
import { readSliceWalletKernelRootOwners } from "../credentialClassification"
import { readSliceWalletRoot } from "../protocol/authorization"
import {
  getKernelValidatorValidationId,
  resolveSliceWalletDeployment,
  resolveSliceWalletRootProfile,
  sliceWalletRootValidators
} from "../protocol/kernel"
import { sliceWalletRecoveryOperationGas } from "../recovery"
import {
  assertRecoveryBudget,
  readRecoveryTransaction,
  recoveryCallBytes
} from "../recoveryFunding"
import {
  encodeSliceWalletHandleOps,
  readSliceWalletUserOperationEvents
} from "../relay/batch"
import { createSliceWalletEoaRotationPayer } from "../rotation/payers"
import type {
  CreateSliceWalletRecoveryRuntimeParameters,
  SliceWalletRecoveryChain,
  SliceWalletRecoveryFunding
} from "../types/recoveryRuntime"
import { getSliceWalletRecoveryStepFunding } from "./progress"

/**
 * The gas limit of every `handleOps` the payer sends: a recovery
 * operation's limits, and 2,900,000 for EntryPoint's overhead and room.
 */
const handleOpsGas =
  sliceWalletRecoveryOperationGas.callGasLimit +
  sliceWalletRecoveryOperationGas.verificationGasLimit +
  sliceWalletRecoveryOperationGas.preVerificationGas +
  2_900_000n

export const verifyRecoveryChain = async (
  client: SliceWalletRecoveryChain["publicClient"],
  chainId: number
) => {
  if ((await client.getChainId()) !== chainId)
    throw new Error(
      `The RPC for ${client.chain.name} does not serve chain ${chainId}.`
    )
}

/**
 * What each of `chainIds` holds of `account`'s root, for a recovery that
 * doesn't know its creation: whether it has code, and the released profile
 * whose root Kernel names there (`resolveSliceWalletRootProfile`; null for
 * a root no released profile installs), or null where the chain didn't
 * answer. One request on each chain, all at once.
 */
export const readSliceWalletRecoveryRoots = ({
  account,
  chainIds,
  connect
}: {
  account: Address
  chainIds: readonly number[]
  connect: CreateSliceWalletRecoveryRuntimeParameters["connect"]
}) =>
  Promise.all(
    chainIds.map(async (chainId) => {
      const read = async () => {
        const network = connect(chainId)
        return readSliceWalletKernelRootOwners({
          accounts: [{ account, owners: [] }],
          client: createPublicClient({
            chain: network.chain,
            transport: network.transport
          })
        })
      }
      const root = await read()
        .then(([answer]) => answer?.root ?? null)
        .catch(() => null)
      if (root === null) return null
      if (root === false) return { deployed: false, profile: null }
      const rootValidator = sliceWalletRootValidators.find(
        (candidate) => getKernelValidatorValidationId(candidate) === root
      )
      return {
        deployed: true,
        profile:
          rootValidator === undefined
            ? null
            : (resolveSliceWalletRootProfile({ chainId, rootValidator })?.id ??
              null)
      }
    })
  )

/**
 * The profile a recovery without the account's creation runs under: the
 * account then recovers only where it is deployed, under the root it holds
 * there, so the first chain's in `roots` whose root a released profile
 * installs answers; profiles that share a root share its recovery modules.
 * Null where every chain answered and none shows one (the account has no
 * code, or a root no released profile installs): recovery runs nowhere
 * then. It throws where none shows one and a chain didn't answer, which may
 * hold the account.
 */
export const pickSliceWalletRecoveryRootProfile = (
  roots: Awaited<ReturnType<typeof readSliceWalletRecoveryRoots>>
) => {
  for (const root of roots) if (root?.profile) return root.profile
  if (roots.includes(null))
    throw new Error("The network could not be reached to read the account.")
  return null
}

/**
 * One chain a recovery rotates the root on: its reads, and the payer that
 * sends every transaction there from its own address. The same account,
 * created the same way, lives at the same address on every chain; where it
 * has no code yet, the payer deploys its authenticated creation first.
 * Nothing is read here: a chain whose RPC doesn't answer is found out by
 * its first read, and leaves the other chains alone.
 */
export const connectSliceWalletRecoveryChain = ({
  account,
  approvals = 1,
  chainId,
  connect,
  factoryVersion,
  payer
}: {
  account: Address
  approvals?: number
  chainId: number
  connect: CreateSliceWalletRecoveryRuntimeParameters["connect"]
  factoryVersion: string
  /** Pays every transaction: the host's key. */
  payer: LocalAccount
}): SliceWalletRecoveryChain => {
  const network = connect(chainId)
  const publicClient = createPublicClient({
    chain: network.chain,
    transport: network.transport
  })
  let served: Promise<void> | null = null
  const verify = () => {
    served ??= verifyRecoveryChain(publicClient, chainId).catch((error) => {
      served = null
      throw error
    })
    return served
  }
  const walletClient = createWalletClient({
    account: payer,
    chain: network.chain,
    transport: network.transport
  })
  const deployment = resolveSliceWalletDeployment({ chainId, factoryVersion })
  const signerModule = deployment.manifest.contracts.weightedSigner.address

  const readDeployed = async () => {
    const code = await publicClient.getCode({ address: account })
    return code !== undefined && code !== "0x"
  }
  /**
   * The root's install hash and which of `owners` it holds; none before the
   * account is deployed here, nor where its root is no WeightedValidator's.
   * One request: an account without code answers the read with nothing.
   */
  const readRoot: SliceWalletRecoveryChain["readRoot"] = async (owners) => {
    const root = await readSliceWalletRoot({
      account,
      chainId,
      client: publicClient,
      owners
    })
    return root.installHash === null
      ? null
      : { installHash: root.installHash, owners: root.owners }
  }

  let budget: bigint | undefined
  let bytes = recoveryCallBytes(approvals)
  const price = (data: Hex | number) => {
    // A refreshed quote must cover any larger call we already tried to send.
    if (typeof data !== "number") bytes = Math.max(bytes, size(data))
    return readRecoveryTransaction({
      chainId,
      client: publicClient,
      gasLimit: handleOpsGas,
      data,
      budget,
      sending: typeof data !== "number"
    })
  }
  const quoteFunding = async (): Promise<SliceWalletRecoveryFunding> => {
    const {
      transaction: { maxFeePerGas },
      requiredEoaBalance
    } = await price(bytes)
    return {
      maxFeePerGas,
      operationGas: {
        callGasLimit: sliceWalletRecoveryOperationGas.callGasLimit,
        preVerificationGas: sliceWalletRecoveryOperationGas.preVerificationGas,
        verificationGasLimit:
          sliceWalletRecoveryOperationGas.verificationGasLimit
      },
      requiredEoaBalance
    }
  }

  const getFunding = async () => {
    const funding = await quoteFunding()
    budget = funding.requiredEoaBalance
    return funding
  }

  const assertFunded = async (transactions = 1) => {
    const [funding, balance] = await Promise.all([
      quoteFunding(),
      publicClient.getBalance({ address: payer.address })
    ])
    const { shortfall } = getSliceWalletRecoveryStepFunding({
      chain: { balance, funding },
      operations: transactions
    })
    if (shortfall > 0n) {
      throw new Error(
        `Fund ${payer.address} with at least ${formatEther(shortfall)} ETH on ${network.chain.name}.`
      )
    }
    assertRecoveryBudget(funding.requiredEoaBalance, budget)
    budget ??= funding.requiredEoaBalance
    return funding
  }

  /** A chain-bound operation (the recovered root's, on this chain alone). */
  const submit: SliceWalletRecoveryChain["submit"] = async (userOperation) => {
    const data = encodeSliceWalletHandleOps({
      beneficiary: payer.address,
      userOperations: [userOperation]
    })
    const { transaction } = await price(data)
    const hash = await walletClient.sendTransaction({
      data,
      to: entryPoint09Address,
      ...transaction
    })
    // Receipts only: a read-only RPC may not serve transactions by hash.
    const receipt = await publicClient.waitForTransactionReceipt({
      checkReplacement: false,
      hash
    })
    if (receipt.status !== "success") {
      throw new Error("EntryPoint recovery transaction reverted.")
    }
    const [operation] = readSliceWalletUserOperationEvents(receipt.logs)
    if (
      operation === undefined ||
      !operation.success ||
      !isAddressEqual(operation.sender, account)
    ) {
      throw new Error("EntryPoint recovery user operation failed.")
    }
    return hash
  }

  return {
    assertFunded,
    chain: network.chain,
    chainId,
    getFunding,
    payer: createSliceWalletEoaRotationPayer({
      account,
      chainId,
      client: publicClient,
      gas: handleOpsGas,
      priceTransaction: price,
      walletClient
    }),
    publicClient,
    readDeployed,
    readRoot,
    signerModule,
    submit,
    verify
  }
}
