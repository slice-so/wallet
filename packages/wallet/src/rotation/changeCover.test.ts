import { describe, expect, test } from "bun:test"
import { parseGwei } from "viem"
import type { SliceWalletAccountTarget } from "../protocol/types/accountTarget"
import { getSliceWalletRelayOperationBatchGas } from "../relay/batch"
import { getSliceWalletRelayCoverGas } from "../relay/cover"
import { getSliceWalletRelayQuote } from "../relay/quote"
import { prepareSliceWalletAccountChange } from "./change"
import { coverSliceWalletAccountChangeOperations } from "./changeCover"
import { planSliceWalletRelayPropagation } from "./propagation"
import {
  chainWith,
  creation,
  creationCall,
  credentialOf,
  first,
  phone,
  stateFor,
  tablet,
  target,
  watch
} from "./test/accountTargetWorld"

const quoteOf = (chainId: number, baseFee: string) => {
  const quote = getSliceWalletRelayQuote({
    baseFeePerGas: parseGwei(baseFee),
    chainId,
    dataFeePerByteWei: 0n,
    maxPriorityFeePerGas: parseGwei("0.001")
  })
  if (quote === null) throw new Error(`No quote on ${chainId}.`)
  return quote
}

const addPhone: SliceWalletAccountTarget = target({
  owners: [credentialOf(first), credentialOf(phone)]
})

/** The change adding phone on Base and OP Mainnet, from their creations. */
const prepared = async () => {
  const chains = await Promise.all(
    [8453, 10].map(async (chainId) => ({
      chainId,
      quote: quoteOf(chainId, "0.01"),
      state: (
        await stateFor(chainWith([], true, chainId), addPhone, {
          passkeys: [first, phone, tablet, watch].map(credentialOf)
        })
      ).state
    }))
  )
  return prepareSliceWalletAccountChange({
    chains,
    creation: { ...creation, call: creationCall },
    previous: creation,
    signer: credentialOf(first),
    target: addPhone
  })
}

/** The most EntryPoint charges an operation. */
const chargedOf = (gas: {
  callGasLimit: bigint
  maxFeePerGas: bigint
  preVerificationGas: bigint
  verificationGasLimit: bigint
}) =>
  (gas.verificationGasLimit + gas.callGasLimit + gas.preVerificationGas) *
  gas.maxFeePerGas

describe("a change's operations covered by another chain's", () => {
  test("shortfalls-only keeps every independently funded operation paying for itself", async () => {
    const { operations, proofLevels } = await prepared()
    const plan = await planSliceWalletRelayPropagation({
      chains: operations.map(({ chainId }) => ({
        chainId,
        quote: quoteOf(chainId, "0.01"),
        state: { funds: { balance: 10n ** 18n, deposit: 0n } }
      })),
      operations,
      proofLevels,
      paymentPolicy: "shortfalls-only"
    })
    expect(plan.operations).toEqual([...operations])
  })

  test("charge nothing there, and the payer repays what they cost on top of its own", async () => {
    const { operations, proofLevels } = await prepared()
    const base = operations.find(({ chainId }) => chainId === 8453)
    const optimism = operations.find(({ chainId }) => chainId === 10)
    if (base === undefined || optimism === undefined)
      throw new Error("Missing operations.")
    const covered = coverSliceWalletAccountChangeOperations({
      covered: [10],
      operations,
      payer: 8453,
      proofLevels,
      quote: quoteOf(8453, "0.01")
    })
    if (covered === null) throw new Error("Nothing was covered.")
    const [paying, free] = covered
    // OP Mainnet's operation is the same but for its fees.
    expect(free).toEqual({
      chainId: 10,
      userOperation: {
        ...optimism.userOperation,
        maxFeePerGas: 0n,
        maxPriorityFeePerGas: 0n
      }
    })
    // Base's repays what the relayer's transaction for OP Mainnet's costs
    // at most there, at its own quote, as gas at Base's price with its base
    // fee an eighth lower, beside its own.
    const costWei =
      (getSliceWalletRelayOperationBatchGas(optimism.userOperation) +
        optimism.userOperation.preVerificationGas) *
      optimism.userOperation.maxFeePerGas
    const repaysGas = getSliceWalletRelayCoverGas({
      costWei,
      quote: quoteOf(8453, "0.01")
    })
    expect(paying?.repaysGas).toBe(repaysGas)
    expect(paying?.userOperation.callData).toBe(base.userOperation.callData)
    expect(
      chargedOf(paying?.userOperation ?? base.userOperation) -
        chargedOf(base.userOperation)
    ).toBeGreaterThanOrEqual(costWei)
  })

  test("leave a chain's catch-up to the payer, and its operation paying for itself", async () => {
    const { operations, proofLevels } = await prepared()
    const catchUpWei = 3_000_000_000_000n
    const behind = operations.map((operation) =>
      operation.chainId === 10 ? { ...operation, catchUpWei } : operation
    )
    const optimism = operations.find(({ chainId }) => chainId === 10)
    const base = operations.find(({ chainId }) => chainId === 8453)
    if (base === undefined || optimism === undefined)
      throw new Error("Missing operations.")
    const covered = coverSliceWalletAccountChangeOperations({
      catchUps: [10],
      operations: behind,
      payer: 8453,
      proofLevels,
      quote: quoteOf(8453, "0.01")
    })
    if (covered === null) throw new Error("Nothing was covered.")
    const [paying, own] = covered
    // OP Mainnet's operation is as it was, its catch-up paid for.
    expect(own).toEqual(optimism)
    // Base's repays the catch-up, as gas at its price with its base fee an
    // eighth lower.
    expect(paying?.repaysGas).toBe(
      getSliceWalletRelayCoverGas({
        costWei: catchUpWei,
        quote: quoteOf(8453, "0.01")
      })
    )
    expect(
      chargedOf(paying?.userOperation ?? base.userOperation) -
        chargedOf(base.userOperation)
    ).toBeGreaterThanOrEqual(catchUpWei)
    // A covered chain's catch-up comes with its operation.
    const whole = coverSliceWalletAccountChangeOperations({
      covered: [10],
      operations: behind,
      payer: 8453,
      proofLevels,
      quote: quoteOf(8453, "0.01")
    })
    expect(whole?.[0]?.repaysGas).toBe(
      getSliceWalletRelayCoverGas({
        costWei:
          (getSliceWalletRelayOperationBatchGas(optimism.userOperation) +
            optimism.userOperation.preVerificationGas) *
            optimism.userOperation.maxFeePerGas +
          catchUpWei,
        quote: quoteOf(8453, "0.01")
      })
    )
    expect(whole?.[1]).toEqual({
      chainId: 10,
      userOperation: {
        ...optimism.userOperation,
        maxFeePerGas: 0n,
        maxPriorityFeePerGas: 0n
      }
    })
  })

  test("are none where the payer names a paymaster, is one of them or has catch-up of its own", async () => {
    const { operations, proofLevels } = await prepared()
    const withPaymaster = operations.map((operation) =>
      operation.chainId === 8453
        ? {
            ...operation,
            userOperation: {
              ...operation.userOperation,
              paymaster: "0x00000000000000000000000000000000000Fa1d0" as const,
              paymasterData: "0x" as const
            }
          }
        : operation
    )
    // A payer with catch-up of its own goes after something itself.
    const behindPayer = operations.map((operation) =>
      operation.chainId === 8453 ? { ...operation, catchUpWei: 1n } : operation
    )
    for (const [given, covered] of [
      [withPaymaster, [10]],
      [operations, [10, 8453]],
      [behindPayer, [10]]
    ] as const)
      expect(
        coverSliceWalletAccountChangeOperations({
          covered,
          operations: given,
          payer: 8453,
          proofLevels,
          quote: quoteOf(8453, "0.01")
        })
      ).toBeNull()
  })
})
