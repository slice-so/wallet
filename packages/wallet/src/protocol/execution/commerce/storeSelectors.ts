import { fundsModuleAbi, sliceCoreAbi, slicerAbi } from "@slicekit/abi"
import { getAbiItem, toFunctionSelector } from "viem"

export const addCurrenciesSelector = toFunctionSelector(
  getAbiItem({ abi: slicerAbi, name: "_addCurrencies" })
)
export const releaseSelector = toFunctionSelector(
  getAbiItem({ abi: slicerAbi, name: "release" })
)
export const batchWithdrawSelector = toFunctionSelector(
  getAbiItem({ abi: fundsModuleAbi, name: "batchWithdraw" })
)
export const sliceSelector = toFunctionSelector(
  getAbiItem({ abi: sliceCoreAbi, name: "slice" })
)
