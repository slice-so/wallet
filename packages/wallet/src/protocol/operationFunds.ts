import { type Address, multicall3Abi, type PublicClient } from "viem"
import {
  sliceWalletEntryPoint,
  sliceWalletSimulationMulticall
} from "./constants"

/** Read the ETH available for transfers and the deposit available only for gas at the same block. */
export const readSliceWalletOperationFunds = async (
  client: Pick<PublicClient, "multicall">,
  account: Address
) => {
  const [balance, deposit] = await client.multicall({
    allowFailure: true,
    batchSize: 0,
    multicallAddress: sliceWalletSimulationMulticall,
    contracts: [
      {
        abi: multicall3Abi,
        address: sliceWalletSimulationMulticall,
        args: [account],
        functionName: "getEthBalance"
      },
      {
        abi: sliceWalletEntryPoint.abi,
        address: sliceWalletEntryPoint.address,
        args: [account],
        functionName: "balanceOf"
      }
    ]
  })
  if (balance.status === "failure") throw balance.error
  if (deposit.status === "failure") throw deposit.error
  return { walletBalance: balance.result, entryPointDeposit: deposit.result }
}
