import { describe, expect, test } from "bun:test"
import {
  getSliceWalletRelayCatchUpCost,
  getSliceWalletRelayCoverGas
} from "./cover"

const quote = {
  maxFeePerGas: 3n,
  preVerificationGas: { fixed: 85_000n, perByte: 20n }
}
const copy = {
  callGasLimit: 200_000n,
  size: 1_000,
  verificationGasLimit: 389_000n
}
/** A creation's factory data of 100 bytes. */
const factoryData = `0x${"00".repeat(100)}` as const

describe("what a chain's catch-up costs", () => {
  test("is each copy as the relayer's transaction for it, at the quote's most per gas", () => {
    // 389,000 + 200,000 + EntryPoint's 200,000 + 20 × 1,000 each, at 3 wei.
    expect(getSliceWalletRelayCatchUpCost({ copies: 1, copy, quote })).toBe(
      809_000n * 3n
    )
    expect(getSliceWalletRelayCatchUpCost({ copies: 3, copy, quote })).toBe(
      3n * 809_000n * 3n
    )
  })

  test("adds the relayer's deployment at the most it is sent with", () => {
    const deployed = (guardians: number) =>
      getSliceWalletRelayCatchUpCost({
        copies: 0,
        copy,
        deployment: { factoryData, guardians },
        quote
      })
    // The creation's 400,000 and a quarter, its transaction's 85,000 and
    // 20 × 100 bytes.
    expect(deployed(0)).toBe(587_000n * 3n)
    // A recovery method of one guardian installed with it: 700,000 more,
    // 30,000 for each further guardian, each with its quarter.
    expect(deployed(1)).toBe(1_462_000n * 3n)
    expect(deployed(3)).toBe(1_537_000n * 3n)
    // Sixteen guardians' 1,550,000 and a quarter pass the 1,500,000 a
    // deployment is sent with at most.
    expect(deployed(16)).toBe(1_587_000n * 3n)
    // With the copies it comes before.
    expect(
      getSliceWalletRelayCatchUpCost({
        copies: 2,
        copy,
        deployment: { factoryData, guardians: 1 },
        quote
      })
    ).toBe((2n * 809_000n + 1_462_000n) * 3n)
  })
})

describe("what an operation that pays first charges for other chains", () => {
  test("is their cost as gas at its price with its base fee an eighth lower", () => {
    // A base fee of 8 and a priority fee of 1: EntryPoint charges 9 a gas
    // unit, and 8 once the base fee fell by an eighth.
    const paying = { maxFeePerGas: 17n, maxPriorityFeePerGas: 1n }
    expect(getSliceWalletRelayCoverGas({ costWei: 800n, quote: paying })).toBe(
      100n
    )
    // Rounded up: never less than the cost.
    expect(getSliceWalletRelayCoverGas({ costWei: 801n, quote: paying })).toBe(
      101n
    )
    // With no base fee, the priority fee alone.
    expect(
      getSliceWalletRelayCoverGas({
        costWei: 800n,
        quote: { maxFeePerGas: 2n, maxPriorityFeePerGas: 2n }
      })
    ).toBe(400n)
  })
})
