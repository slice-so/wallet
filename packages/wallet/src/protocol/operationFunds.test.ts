import { expect, it } from "bun:test"
import {
  decodeFunctionData,
  getAbiItem,
  multicall3Abi,
  numberToHex
} from "viem"
import { sliceWalletEntryPoint } from "./constants"
import { readSliceWalletOperationFunds } from "./operationFunds"
import { recordMulticalls } from "./test/recordMulticalls"

it("reads the ETH balance and gas deposit in one call despite a small client batch size", async () => {
  const account = "0x1111111111111111111111111111111111111111"
  const { client, requests } = recordMulticalls((data) => {
    const read = decodeFunctionData({
      abi: [
        getAbiItem({ abi: multicall3Abi, name: "getEthBalance" }),
        getAbiItem({ abi: sliceWalletEntryPoint.abi, name: "balanceOf" })
      ],
      data
    })
    expect(read.args).toEqual([account])
    return numberToHex(read.functionName === "getEthBalance" ? 7 : 3, {
      size: 32
    })
  })
  expect(await readSliceWalletOperationFunds(client, account)).toEqual({
    walletBalance: 7n,
    entryPointDeposit: 3n
  })
  expect(requests).toEqual([{ method: "eth_call", block: "latest", calls: 2 }])
})
