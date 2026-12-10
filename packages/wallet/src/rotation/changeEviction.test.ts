import { describe, expect, test } from "bun:test"
import {
  encodeAbiParameters,
  encodeFunctionData,
  pad,
  parseGwei,
  toHex
} from "viem"
import { decodeKernelCalls } from "../kernel/execution"
import { getSliceWalletEvictableModules } from "../protocol/evictableModules"
import { kernelAccountAbi } from "../protocol/kernel"
import { createRecoveryPermission } from "../protocol/recovery"
import type { SliceWalletAccountTarget } from "../protocol/types/accountTarget"
import type { SliceWalletRecoveryGuardians } from "../protocol/types/recovery"
import { getSliceWalletRelayQuote } from "../relay/quote"
import type { SliceWalletAccountEviction } from "../types/rotation"
import { prepareSliceWalletAccountChange } from "./change"
import { getSliceWalletAccountChangeGas } from "./estimate"
import { addOwnerCall } from "./test/accountChangeFixtures"
import {
  account,
  chainId,
  chainWith,
  creation,
  creationCall,
  credentialOf,
  first,
  markerNames,
  nameOf,
  phone,
  stateFor,
  target
} from "./test/accountTargetWorld"

const [parentExecutor] = getSliceWalletEvictableModules(chainId).executors
if (parentExecutor === undefined) throw new Error("No ParentExecutor.")

/** The link's uninstall, as `getSliceWalletAccountEvictions` builds it. */
const unlink: SliceWalletAccountEviction = {
  calls: [
    {
      data: encodeFunctionData({
        abi: kernelAccountAbi,
        args: [
          2n,
          parentExecutor,
          encodeAbiParameters(
            [{ type: "bytes" }, { type: "bytes" }],
            ["0x", "0x"]
          )
        ],
        functionName: "uninstallModule"
      }),
      to: account,
      value: 0n
    }
  ],
  kind: "parent",
  module: parentExecutor
}

const quote = getSliceWalletRelayQuote({
  baseFeePerGas: parseGwei("0.01"),
  chainId,
  dataFeePerByteWei: 0n,
  maxPriorityFeePerGas: parseGwei("0.001")
})
if (quote === null) throw new Error("No quote.")

const prepare = async (
  of: SliceWalletAccountTarget,
  evictions: readonly SliceWalletAccountEviction[]
) => {
  const prepared = prepareSliceWalletAccountChange({
    chains: [
      {
        chainId,
        evictions,
        quote,
        state: (await stateFor(chainWith([]), of)).state
      }
    ],
    creation: { ...creation, call: creationCall },
    previous: creation,
    signer: credentialOf(first),
    target: of
  })
  expect(prepared.skipped).toEqual([])
  const [operation] = prepared.operations
  if (operation === undefined) throw new Error("No operation.")
  const calls = decodeKernelCalls(operation.userOperation.callData).map(
    ({ data, to, value }) => ({ data: data ?? "0x", to, value: value ?? 0n })
  )
  return { calls, operation }
}

const labelOf = (call: Parameters<typeof nameOf>[0]) =>
  call.data === unlink.calls[0]?.data ? "unlink" : nameOf(call)

describe("an account change's evictions", () => {
  test("ride in the chain's own operation before its markers, its gas counting them", async () => {
    const addPhone = target({
      owners: [credentialOf(first), credentialOf(phone)]
    })
    const { calls, operation } = await prepare(addPhone, [unlink])
    expect(calls.map(labelOf)).toEqual([
      nameOf(addOwnerCall(phone)),
      "unlink",
      ...markerNames
    ])
    expect(operation.userOperation.callGasLimit).toBe(
      getSliceWalletAccountChangeGas({ calls, chainId, owners: 1 }).callGasLimit
    )
  })

  test("are left out where they would take the operation's call budget to the relay's cap, the change going on", async () => {
    // Sixteen guardians: the most call gas a change takes.
    const sixteen: SliceWalletRecoveryGuardians = {
      guardians: Array.from({ length: 16 }, (_, index) => ({
        address: pad(toHex(index + 1), { size: 20 }),
        weight: 1
      })),
      threshold: 1
    }
    const wide = target({
      recovery: {
        permissionId: createRecoveryPermission({
          chainId,
          recoveryGuardians: sixteen
        }).id,
        recoveryGuardians: sixteen
      },
      version: 2
    })
    const { calls } = await prepare(wide, [unlink])
    expect(calls.map(labelOf)).not.toContain("unlink")
    expect(calls.map(labelOf).slice(-2)).toEqual(markerNames)
  })
})
