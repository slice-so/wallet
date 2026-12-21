import { describe, expect, test } from "bun:test"
import {
  type Address,
  encodeAbiParameters,
  keccak256,
  padHex,
  stringToHex,
  toHex,
  zeroAddress
} from "viem"
import { collectSliceWalletSimulationAssetChanges } from "./simulationAssets"
import {
  omittedSimulationChanges,
  selectSimulationReads
} from "./simulationSnapshots"

const account = "0x1000000000000000000000000000000000000001"
const counterparty = "0x2000000000000000000000000000000000000002"
const erc20 = "0x3000000000000000000000000000000000000003"
const erc721 = "0x4000000000000000000000000000000000000004"
const erc1155 = "0x5000000000000000000000000000000000000005"
const operator = "0x6000000000000000000000000000000000000006"
const nativeTransferEmitter =
  "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" as const

const topic = (signature: string) => keccak256(stringToHex(signature))
const addressTopic = (address: Address) => padHex(address, { size: 32 })

describe("simulation asset discovery", () => {
  test("keeps fungible and NFT transfers in their correct asset models", () => {
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: nativeTransferEmitter,
          data: toHex(10n, { size: 32 }),
          topics: [
            topic("Transfer(address,address,uint256)"),
            addressTopic(account),
            addressTopic(counterparty)
          ]
        },
        {
          address: nativeTransferEmitter,
          data: toHex(5n, { size: 32 }),
          topics: [
            topic("Transfer(address,address,uint256)"),
            addressTopic(counterparty),
            addressTopic(account)
          ]
        },
        {
          address: erc20,
          data: toHex(25n, { size: 32 }),
          topics: [
            topic("Transfer(address,address,uint256)"),
            addressTopic(account),
            addressTopic(counterparty)
          ]
        },
        {
          address: erc721,
          data: "0x",
          topics: [
            topic("Transfer(address,address,uint256)"),
            addressTopic(counterparty),
            addressTopic(account),
            toHex(42n, { size: 32 })
          ]
        },
        {
          address: erc1155,
          data: encodeAbiParameters(
            [{ type: "uint256" }, { type: "uint256" }],
            [7n, 3n]
          ),
          topics: [
            topic("TransferSingle(address,address,address,uint256,uint256)"),
            addressTopic(operator),
            addressTopic(account),
            addressTopic(counterparty)
          ]
        }
      ],
      account
    )

    expect([...changes.tokens.values()]).toEqual([erc20])
    expect(changes.outgoingTransfers).toEqual([
      { amount: 25n, currency: erc20, recipient: counterparty },
      { amount: 10n, currency: null, recipient: counterparty }
    ])
    expect(changes.nftTransfers).toEqual([
      {
        amount: "1",
        collection: erc721,
        direction: "in",
        from: counterparty,
        standard: "erc721",
        to: account,
        tokenId: "42"
      },
      {
        amount: "3",
        collection: erc1155,
        direction: "out",
        from: account,
        standard: "erc1155",
        to: counterparty,
        tokenId: "7"
      }
    ])
  })

  test("aggregates and bounds wallet-originated fungible transfers", () => {
    const transferLogs = Array.from({ length: 66 }, (_, index) => {
      const recipient = toHex(BigInt(index + 1), { size: 20 }) as Address
      return {
        address: nativeTransferEmitter,
        data: toHex(index === 0 ? 2n : 1n, { size: 32 }),
        topics: [
          topic("Transfer(address,address,uint256)"),
          addressTopic(account),
          addressTopic(
            index === 1 ? (toHex(1n, { size: 20 }) as Address) : recipient
          )
        ]
      }
    })
    const changes = collectSliceWalletSimulationAssetChanges(
      transferLogs,
      account
    )

    expect(changes.outgoingTransfers).toHaveLength(64)
    expect(changes.outgoingTransfers[0]).toEqual({
      amount: 3n,
      currency: null,
      recipient: toHex(1n, { size: 20 })
    })
    expect(changes.outgoingTransfersOmitted).toBe(1)
  })

  test("decodes bounded ERC-1155 batches and wallet self-transfers", () => {
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: erc1155,
          data: encodeAbiParameters(
            [{ type: "uint256[]" }, { type: "uint256[]" }],
            [
              [1n, 2n],
              [4n, 5n]
            ]
          ),
          topics: [
            topic("TransferBatch(address,address,address,uint256[],uint256[])"),
            addressTopic(zeroAddress),
            addressTopic(account),
            addressTopic(account)
          ]
        }
      ],
      account
    )

    expect(
      changes.nftTransfers.map(({ amount, direction, tokenId }) => ({
        amount,
        direction,
        tokenId
      }))
    ).toEqual([
      { amount: "4", direction: "self", tokenId: "1" },
      { amount: "5", direction: "self", tokenId: "2" }
    ])
  })

  test("decodes ERC-721/1155 operator grants and revocations for the account", () => {
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: erc721,
          data: toHex(1n, { size: 32 }),
          topics: [
            topic("ApprovalForAll(address,address,bool)"),
            addressTopic(counterparty),
            addressTopic(operator)
          ]
        },
        {
          address: erc1155,
          data: toHex(0n, { size: 32 }),
          topics: [
            topic("ApprovalForAll(address,address,bool)"),
            addressTopic(account),
            addressTopic(operator)
          ]
        },
        {
          address: erc721,
          data: toHex(0n, { size: 32 }),
          topics: [
            topic("ApprovalForAll(address,address,bool)"),
            addressTopic(account),
            addressTopic(counterparty)
          ]
        }
      ],
      account
    )

    expect(
      [...changes.nftApprovals.values()].sort((left, right) =>
        left.collection
          .toLowerCase()
          .localeCompare(right.collection.toLowerCase())
      )
    ).toEqual([
      { approved: false, collection: erc721, operator: counterparty },
      { approved: false, collection: erc1155, operator }
    ])
    // Grants made by other owners never enter the result.
    expect(
      changes.nftApprovals.has(`${erc721.toLowerCase()}:${operator}`)
    ).toBe(false)
  })

  test("keeps the last operator event when a collection emits several", () => {
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: erc721,
          data: toHex(1n, { size: 32 }),
          topics: [
            topic("ApprovalForAll(address,address,bool)"),
            addressTopic(account),
            addressTopic(operator)
          ]
        },
        {
          address: erc721,
          data: toHex(0n, { size: 32 }),
          topics: [
            topic("ApprovalForAll(address,address,bool)"),
            addressTopic(account),
            addressTopic(operator)
          ]
        }
      ],
      account
    )

    expect([...changes.nftApprovals.values()]).toEqual([
      { approved: false, collection: erc721, operator }
    ])
  })

  test("ignores operator events with non-boolean approval data", () => {
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: erc721,
          data: toHex(2n, { size: 32 }),
          topics: [
            topic("ApprovalForAll(address,address,bool)"),
            addressTopic(account),
            addressTopic(operator)
          ]
        }
      ],
      account
    )

    expect(changes.nftApprovals.size).toBe(0)
  })

  test("bounds collectible transfers and reports the omitted remainder", () => {
    const transfers: readonly {
      address: `0x${string}`
      data: `0x${string}`
      topics: readonly `0x${string}`[]
    }[] = Array.from({ length: 70 }, (_, index) => ({
      address: erc721,
      data: "0x",
      topics: [
        topic("Transfer(address,address,uint256)"),
        addressTopic(zeroAddress),
        addressTopic(account),
        toHex(BigInt(index), { size: 32 })
      ]
    }))
    const changes = collectSliceWalletSimulationAssetChanges(transfers, account)

    expect(changes.nftTransfers).toHaveLength(64)
    expect(changes.nftTransfersOmitted).toBe(6)
  })

  test("counts every item of an oversized ERC-1155 batch, retained or omitted", () => {
    const batchIds = Array.from({ length: 130 }, (_, index) => BigInt(index))
    const batchAmounts = batchIds.map((id) => id + 1n)
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: erc1155,
          data: encodeAbiParameters(
            [{ type: "uint256[]" }, { type: "uint256[]" }],
            [batchIds, batchAmounts]
          ),
          topics: [
            topic("TransferBatch(address,address,address,uint256[],uint256[])"),
            addressTopic(zeroAddress),
            addressTopic(account),
            addressTopic(counterparty)
          ]
        }
      ],
      account
    )

    expect(changes.nftTransfers).toHaveLength(64)
    expect(changes.nftTransfersOmitted).toBe(66)
    // The retained items are the first ones in batch order.
    expect(changes.nftTransfers[0]).toMatchObject({ tokenId: "0" })
    expect(changes.nftTransfers[63]).toMatchObject({ tokenId: "63" })
  })

  test("accounts for every item of a very large batch without retaining it", () => {
    const itemCount = 5000
    const batchIds = Array.from({ length: itemCount }, (_, index) =>
      BigInt(index)
    )
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: erc1155,
          data: encodeAbiParameters(
            [{ type: "uint256[]" }, { type: "uint256[]" }],
            [batchIds, batchIds]
          ),
          topics: [
            topic("TransferBatch(address,address,address,uint256[],uint256[])"),
            addressTopic(zeroAddress),
            addressTopic(account),
            addressTopic(counterparty)
          ]
        }
      ],
      account
    )

    expect(changes.nftTransfers).toHaveLength(64)
    expect(changes.nftTransfersOmitted).toBe(itemCount - 64)
  })

  test("finds Permit2 allowances, single collectible approvals and wrapped ETH of the account", () => {
    const permit2: Address = "0x000000000022D473030F116dDEE9F6B43aC78BA3"
    const weth: Address = "0x4200000000000000000000000000000000000006"
    const otherToken: Address = "0x7000000000000000000000000000000000000007"
    const permit2Allowance = (
      signature: string,
      owner: Address,
      token: Address
    ) => ({
      address: permit2,
      data: encodeAbiParameters(
        [{ type: "uint160" }, { type: "uint48" }],
        [1n, 1]
      ),
      topics: [
        topic(signature),
        addressTopic(owner),
        addressTopic(token),
        addressTopic(operator)
      ]
    })
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        permit2Allowance(
          "Approval(address,address,address,uint160,uint48)",
          account,
          erc20
        ),
        // A signed permit for another token, and the same allowance again.
        permit2Allowance(
          "Permit(address,address,address,uint160,uint48,uint48)",
          account,
          otherToken
        ),
        permit2Allowance(
          "Approval(address,address,address,uint160,uint48)",
          account,
          erc20
        ),
        // Another owner's allowance, and the same event from another contract.
        permit2Allowance(
          "Approval(address,address,address,uint160,uint48)",
          counterparty,
          erc721
        ),
        {
          ...permit2Allowance(
            "Approval(address,address,address,uint160,uint48)",
            account,
            erc1155
          ),
          address: counterparty
        },
        {
          address: permit2,
          data: encodeAbiParameters(
            [{ type: "address" }, { type: "address" }],
            [erc1155, counterparty]
          ),
          topics: [
            topic("Lockdown(address,address,address)"),
            addressTopic(account)
          ]
        },
        // ERC-721 indexes the token ID; ERC-20's three-topic event stays an
        // allowance.
        {
          address: erc721,
          data: "0x",
          topics: [
            topic("Approval(address,address,uint256)"),
            addressTopic(account),
            addressTopic(operator),
            toHex(42n, { size: 32 })
          ]
        },
        {
          address: erc721,
          data: "0x",
          topics: [
            topic("Approval(address,address,uint256)"),
            addressTopic(counterparty),
            addressTopic(operator),
            toHex(43n, { size: 32 })
          ]
        },
        {
          address: weth,
          data: toHex(5n, { size: 32 }),
          topics: [topic("Withdrawal(address,uint256)"), addressTopic(account)]
        },
        {
          address: otherToken,
          data: toHex(5n, { size: 32 }),
          topics: [
            topic("Deposit(address,uint256)"),
            addressTopic(counterparty)
          ]
        }
      ],
      account
    )

    expect([...changes.permit2Approvals.values()]).toEqual([
      { spender: operator, token: erc20 },
      { spender: operator, token: otherToken },
      { spender: counterparty, token: erc1155 }
    ])
    expect([...changes.nftTokenApprovals.values()]).toEqual([
      { collection: erc721, tokenId: 42n }
    ])
    expect(changes.approvals.size).toBe(0)
    // Permit2's tokens and the unwrapped WETH are read for balances; other
    // owners' and other contracts' events add nothing.
    expect([...changes.tokens.values()]).toEqual([
      erc20,
      otherToken,
      erc1155,
      weth
    ])
  })

  test("ignores unrelated batches entirely, including their size", () => {
    const batchIds = Array.from({ length: 5000 }, (_, index) => BigInt(index))
    const changes = collectSliceWalletSimulationAssetChanges(
      [
        {
          address: erc1155,
          data: encodeAbiParameters(
            [{ type: "uint256[]" }, { type: "uint256[]" }],
            [batchIds, batchIds]
          ),
          topics: [
            topic("TransferBatch(address,address,address,uint256[],uint256[])"),
            addressTopic(zeroAddress),
            addressTopic(operator),
            addressTopic(counterparty)
          ]
        }
      ],
      account
    )

    expect(changes.nftTransfers).toHaveLength(0)
    expect(changes.nftTransfersOmitted).toBe(0)
  })
})

test("keeps outgoing collectibles and called collections ahead of overflow", () => {
  const transfer = (address: Address, from: Address, to: Address) => ({
    address,
    data: "0x" as const,
    topics: [
      topic("Transfer(address,address,uint256)"),
      addressTopic(from),
      addressTopic(to),
      toHex(42n, { size: 32 })
    ]
  })
  const grant = (address: Address) => ({
    address,
    data: toHex(1n, { size: 32 }),
    topics: [
      topic("ApprovalForAll(address,address,bool)"),
      addressTopic(account),
      addressTopic(operator)
    ]
  })
  const logs = Array.from({ length: 64 }, (_, i) =>
    toHex(i + 1, { size: 20 })
  ).flatMap((address) => [
    transfer(address, counterparty, account),
    grant(address)
  ])
  const result = collectSliceWalletSimulationAssetChanges(
    [...logs, transfer(erc721, account, counterparty), grant(erc1155)],
    account,
    new Set([erc1155, ...logs.slice(0, 126).map((log) => log.address)])
  )
  expect(result.nftTransfers).toHaveLength(64)
  expect(result.nftTransfers[0]).toMatchObject({
    collection: erc721,
    direction: "out"
  })
  expect(result.nftTransfersOmitted).toBe(1)
  expect(result.nftApprovals.size).toBe(64)
  expect(result.nftApprovals.get(`${erc1155}:${operator}`)).toEqual({
    collection: erc1155,
    operator,
    approved: true
  })
  const revocations = logs
    .filter((_, index) => index % 2 === 1)
    .map((item) => ({ ...item, data: toHex(0n, { size: 32 }) }))
  const operators = collectSliceWalletSimulationAssetChanges(
    [...revocations, grant(erc721)],
    account,
    new Set(revocations.map((item) => item.address))
  )
  expect(operators.nftApprovals.has(`${erc721}:${operator}`)).toBe(true)
  expect(operators.outgoingChangesOmitted).toBe(0)
  expect(result.nftApprovalsOmitted).toBe(1)
  expect(result.outgoingChangesOmitted).toBe(1)
})

test("reserves snapshot reads for outgoing tokens and targeted unlimited approvals", () => {
  const event = (address: Address, approval: boolean, out: boolean) => ({
    address,
    topics: [
      topic(
        approval
          ? "Approval(address,address,uint256)"
          : "Transfer(address,address,uint256)"
      ),
      addressTopic(out ? account : counterparty),
      addressTopic(out ? counterparty : account)
    ],
    data: toHex(approval ? (1n << 256n) - 1n : 5n, { size: 32 })
  })
  const incoming = Array.from({ length: 64 }, (_, i) =>
    event(toHex(i + 1, { size: 20 }), false, false)
  )
  const hints = collectSliceWalletSimulationAssetChanges(
    [...incoming, event(erc20, false, true), event(erc20, true, true)],
    account
  )
  const reads = selectSimulationReads(
    hints,
    new Set(incoming.map((log) => log.address))
  )
  expect(reads.tokenAddresses).toContain(erc20)
  expect(reads.approvals.get(`${erc20}:${counterparty}`)).toEqual({
    token: erc20,
    spender: counterparty
  })
  expect(omittedSimulationChanges(reads, hints, hints, () => {})).toBe(0)
  const grants = collectSliceWalletSimulationAssetChanges(
    [
      ...incoming.map(({ address }) => event(address, true, true)),
      event(erc20, true, true)
    ],
    account
  )
  const capped = selectSimulationReads(grants, new Set([erc20]))
  expect(capped.approvals.size).toBe(32)
  expect(capped.approvals.has(`${erc20}:${counterparty}`)).toBe(true)
  expect(omittedSimulationChanges(capped, grants, grants, () => {})).toBe(33)
})

test("ignores undecodable events for other accounts but reports unreadable participants", () => {
  const unrelated = [
    ["Transfer(address,address,uint256)", counterparty, operator],
    ["Approval(address,address,uint256)", counterparty, operator],
    ["ApprovalForAll(address,address,bool)", counterparty, operator],
    [
      "TransferSingle(address,address,address,uint256,uint256)",
      operator,
      counterparty,
      operator
    ],
    [
      "TransferBatch(address,address,address,uint256[],uint256[])",
      operator,
      counterparty,
      operator
    ]
  ] as const
  const logs = unrelated.map(
    ([signature, ...addresses]) =>
      ({
        address: erc20,
        data: "0x12",
        topics: [topic(signature), ...addresses.map(addressTopic)]
      }) as const
  )
  expect(
    collectSliceWalletSimulationAssetChanges(logs, account).unread.size
  ).toBe(0)
  const unread = collectSliceWalletSimulationAssetChanges(
    [
      {
        address: erc721,
        data: "0x",
        topics: [
          topic("Transfer(address,address,uint256)"),
          "0x",
          addressTopic(operator)
        ]
      }
    ],
    account
  )
  expect([...unread.unread]).toEqual([[erc721, new Set(["balance"])]])
})
