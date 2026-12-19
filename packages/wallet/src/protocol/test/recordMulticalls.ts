import {
  createPublicClient,
  custom,
  decodeFunctionData,
  encodeFunctionResult,
  type Hex,
  multicall3Abi,
  type PublicClient,
  type Transport
} from "viem"
import { base } from "viem/chains"

type RequestRecord = { method: string; block: string; calls?: number }

/** Record actual RPC batches even when the client's calldata limit would split them. */
export const recordMulticalls = (
  answer: (data: Hex) => Hex
): {
  client: PublicClient<Transport, typeof base>
  requests: RequestRecord[]
} => {
  const requests: RequestRecord[] = []
  const client = createPublicClient({
    chain: base,
    batch: { multicall: { batchSize: 64 } },
    transport: custom(
      {
        async request({ method, params }) {
          if (method === "eth_getCode") {
            requests.push({ method, block: params[1] })
            return "0x6000"
          }
          if (method !== "eth_call") throw new Error(`Unexpected ${method}`)
          const [{ data }, block] = params as [{ data: Hex }, string]
          const batch = decodeFunctionData({ abi: multicall3Abi, data })
          if (batch.functionName !== "aggregate3")
            throw new Error("Expected aggregate3")
          requests.push({ method, block, calls: batch.args[0].length })
          return encodeFunctionResult({
            abi: multicall3Abi,
            functionName: "aggregate3",
            result: batch.args[0].map(({ callData }) => ({
              success: true,
              returnData: answer(callData)
            }))
          })
        }
      },
      { retryCount: 0 }
    )
  })
  return { client, requests }
}
