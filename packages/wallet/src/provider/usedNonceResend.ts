import type { Address, Client, Hex } from "viem"
import {
  getUserOperationHash,
  type SmartAccount
} from "viem/account-abstraction"
import { isSliceBundlerNonceUsedRejection } from "../execution/utils/bundlerRejection"
import {
  readSettledOperationHash,
  sliceUserOperationReceiptVisibilityMs
} from "../execution/utils/userOperationSettlement"

const sleep = (ms: number) =>
  new Promise<void>((resolve) => setTimeout(resolve, ms))

/**
 * Sends an account's operation (`send` builds, signs and submits it). When
 * the bundler refuses it at a used nonce, the refusal doesn't say which
 * operation used it: this one may have, through a bundler whose answer was
 * lost before a fallback refused it again. So the refused operation stays the
 * call's until a settled block decides (`readSettledOperationHash`). Only
 * once it provably never ran, because another operation ran at its nonce
 * (one the account sent from another page while this one's prompt was open,
 * say), is it built and signed once more on the next nonce.
 *
 * A nonce used in the last blocks can't be settled yet: the check waits out
 * the receipt window once. Where the refused operation ran, or the chain
 * still can't say, the call answers with its hash, whose status tells.
 */
export const sendAgainOnUsedNonce = async ({
  account,
  chainId,
  client,
  readReceipt,
  send,
  wait = sleep
}: {
  account: SmartAccount
  chainId: number
  /** Reads the chain the operation runs on. */
  client: Client
  /** Null while the operation has no receipt. */
  readReceipt: (hash: Hex) => Promise<object | null>
  send: (account: SmartAccount) => Promise<Hex>
  wait?: (ms: number) => Promise<void>
}) => {
  const signed: { hash: Hex; nonce: bigint; sender: Address }[] = []
  const observed: SmartAccount = {
    ...account,
    signUserOperation: async (parameters) => {
      const signature = await account.signUserOperation(parameters)
      const sender = parameters.sender ?? account.address
      // Slice accounts run on EntryPoint 0.9 (`createSliceWalletAccountBundler`).
      signed.push({
        hash: getUserOperationHash({
          chainId,
          entryPointAddress: account.entryPoint.address,
          entryPointVersion: "0.9",
          userOperation: { ...parameters, sender, signature }
        }),
        nonce: parameters.nonce,
        sender
      })
      return signature
    }
  }
  try {
    return await send(observed)
  } catch (error) {
    // The last operation signed is the one the bundler refused. One signed
    // before it at its nonce, whose paymaster a bundler refused, may have run
    // through another bundler.
    const refused = signed.at(-1)
    if (refused === undefined || !isSliceBundlerNonceUsedRejection(error))
      throw error
    const hashes = signed
      .filter(({ nonce }) => nonce === refused.nonce)
      .map(({ hash }) => hash)
    const resolve = async () => {
      for (const hash of hashes) {
        if ((await readReceipt(hash)) !== null) return hash
      }
      return readSettledOperationHash(client, refused).catch(() => null)
    }
    try {
      let hash = await resolve()
      if (hash === null) {
        await wait(sliceUserOperationReceiptVisibilityMs)
        hash = await resolve()
      }
      if (hash !== null) return hashes.includes(hash) ? hash : send(account)
    } catch {
      // Its receipt couldn't be read: it may still have run.
    }
    return refused.hash
  }
}
