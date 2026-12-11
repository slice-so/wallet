import { toFunctionSelector } from "viem"

// Keep the full commerce ABIs out of the standalone policy bundle.
export const addCurrenciesSelector = toFunctionSelector(
  "_addCurrencies(address[])"
)
export const releaseSelector = toFunctionSelector(
  "release(address,address,bool)"
)
export const batchWithdrawSelector = toFunctionSelector(
  "batchWithdraw(address,address[])"
)
export const sliceSelector = toFunctionSelector(
  "slice(((address,uint32,bool)[],uint256,address[],uint256,uint40,address,uint8,uint8))"
)
