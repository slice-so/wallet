import { type Address, getAddress, type Hex, toHex } from "viem"
import type { SliceWalletPublicClient } from "../types/account"
import { readSliceWalletHandleOpsFailure } from "./batch"

export const readSimulatedHandleOpsFailure = (
  result: Awaited<ReturnType<typeof simulateSliceWalletRelayCalls>>[number]
) => {
  const revert =
    result.returnData !== undefined && result.returnData !== "0x"
      ? result.returnData
      : result.error?.data !== undefined &&
          /^0x[0-9a-f]*$/i.test(result.error.data)
        ? result.error.data
        : undefined
  return revert === undefined ? null : readSliceWalletHandleOpsFailure(revert)
}

/**
 * Runs `calls` in one block on the chain as it stands, without sending
 * them: one `eth_simulateV1` at `latest`, with no validation of nonces
 * (and Arbitrum takes no gas for a call's data on Ethereum). With `fees`,
 * the block has their base fee and each call is priced as sent with them,
 * so the block's base fee and each call's gas price are what they would be
 * on chain; without them both are 0. Whether a call's sender can pay is
 * its send's to answer: with `fees`, each sender holds what its calls' gas
 * costs at them. Answers each call's result, in order. Throws when the
 * chain answers another simulation: another number of blocks or of calls.
 */
export const simulateSliceWalletRelayCalls = async ({
  calls,
  chainId,
  client,
  fees
}: {
  calls: readonly { data: Hex; from: Address; gas: bigint; to: Address }[]
  chainId: number
  client: SliceWalletPublicClient
  /** The base fee the calls run at, and the fees they are sent with. */
  fees?: {
    baseFeePerGas: bigint
    maxFeePerGas: bigint
    maxPriorityFeePerGas: bigint
  }
}) => {
  const costs = new Map<Address, bigint>()
  if (fees !== undefined)
    for (const { from, gas } of calls) {
      const sender = getAddress(from)
      costs.set(sender, (costs.get(sender) ?? 0n) + gas * fees.maxFeePerGas)
    }
  const blocks = await client.request({
    method: "eth_simulateV1",
    params: [
      {
        blockStateCalls: [
          {
            ...(fees === undefined
              ? {}
              : {
                  blockOverrides: { baseFeePerGas: toHex(fees.baseFeePerGas) },
                  stateOverrides: Object.fromEntries(
                    [...costs].map(([sender, cost]) => [
                      sender,
                      { balance: toHex(cost) }
                    ])
                  )
                }),
            calls: calls.map(({ data, from, gas, to }) => ({
              data,
              from,
              gas: toHex(gas),
              to,
              ...(fees === undefined
                ? {}
                : {
                    maxFeePerGas: toHex(fees.maxFeePerGas),
                    maxPriorityFeePerGas: toHex(fees.maxPriorityFeePerGas)
                  })
            }))
          }
        ],
        validation: false
      },
      "latest"
    ]
  })
  const results = blocks?.[0]?.calls
  if (blocks?.length !== 1 || results?.length !== calls.length)
    throw new Error(`Chain ${chainId} answered another simulation.`)
  return results
}

/** A simulated call's gas: it throws for a call the node answered without it. */
export const readSliceWalletRelaySimulatedGas = (
  chainId: number,
  { gasUsed }: { gasUsed?: string }
) => {
  if (typeof gasUsed !== "string" || !/^0x[0-9a-f]+$/i.test(gasUsed))
    throw new Error(`Chain ${chainId} answered a call without its gas.`)
  return BigInt(gasUsed)
}
