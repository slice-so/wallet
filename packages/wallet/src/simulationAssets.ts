import {
  type Address,
  decodeAbiParameters,
  getAddress,
  type Hex,
  isAddress,
  keccak256,
  stringToHex
} from "viem"
import {
  sliceWalletEntryPoint,
  sliceWalletPermit2Address
} from "./protocol/constants"
import type { SliceWalletNftTransfer } from "./types"

const transferTopic = keccak256(
  stringToHex("Transfer(address,address,uint256)")
)
// ERC-20's with three topics; ERC-721's indexes the token ID as a fourth.
const approvalTopic = keccak256(
  stringToHex("Approval(address,address,uint256)")
)
// Wrapped ETH's events for wrapping and unwrapping, which move its balance
// without a Transfer.
const depositTopic = keccak256(stringToHex("Deposit(address,uint256)"))
const withdrawalTopic = keccak256(stringToHex("Withdrawal(address,uint256)"))
// Permit2's allowance changes: an approval, a signed permit and a lockdown.
const permit2ApprovalTopic = keccak256(
  stringToHex("Approval(address,address,address,uint160,uint48)")
)
const permit2PermitTopic = keccak256(
  stringToHex("Permit(address,address,address,uint160,uint48,uint48)")
)
const permit2LockdownTopic = keccak256(
  stringToHex("Lockdown(address,address,address)")
)
const approvalForAllTopic = keccak256(
  stringToHex("ApprovalForAll(address,address,bool)")
)
const transferSingleTopic = keccak256(
  stringToHex("TransferSingle(address,address,address,uint256,uint256)")
)
const transferBatchTopic = keccak256(
  stringToHex("TransferBatch(address,address,address,uint256[],uint256[])")
)
const nativeTransferEmitter = "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
const permit2 = sliceWalletPermit2Address.toLowerCase()

/** Display bound so log-heavy transactions cannot flood the confirmation frame. */
const maximumNftChangesPerKind = 64
const maximumOutgoingTransfers = 64

const topicAddress = (value: Hex): Address | null => {
  if (
    value.length !== 66 ||
    value.slice(2, 26) !== "000000000000000000000000"
  ) {
    return null
  }
  const candidate = `0x${value.slice(26)}`
  return isAddress(candidate) ? getAddress(candidate) : null
}

const word = (value: Hex): bigint | null =>
  value.length === 66 ? BigInt(value) : null

const direction = (
  account: string,
  from: Address,
  to: Address
): SliceWalletNftTransfer["direction"] =>
  from.toLowerCase() === account
    ? to.toLowerCase() === account
      ? "self"
      : "out"
    : "in"

export const collectSliceWalletSimulationAssetChanges = (
  logs: readonly {
    address: Address
    data: Hex
    topics: readonly Hex[]
  }[],
  account: Address,
  targets: ReadonlySet<string> = new Set()
) => {
  const normalizedAccount = account.toLowerCase()
  const approvals = new Map<string, { spender: Address; token: Address }>()
  const nftApprovals = new Map<
    string,
    { approved: boolean; collection: Address; operator: Address }
  >()
  // One ERC-721 token's approved address, by collection and token ID.
  const nftTokenApprovals = new Map<
    string,
    { collection: Address; tokenId: bigint }
  >()
  const nftTransfers: SliceWalletNftTransfer[] = []
  let transferCount = 0
  let outgoingNfts = 0
  const grantedOperators = new Set<string>()
  const tokenSpenders = new Map<string, Set<Address>>()
  const limits = new Map<string, bigint[]>()
  const permit2Limits = new Map<string, bigint[]>()
  const outgoingTokens = new Set<string>()
  const recordLimit = (
    map: Map<string, bigint[]>,
    key: string,
    amount: bigint
  ) => {
    const entries = map.get(key)
    if (entries) entries.push(amount)
    else if (amount > 0n) map.set(key, [amount])
  }
  const unread = new Map<Address, Set<"balance" | "allowance">>()
  const priority = (address: string, outgoing: boolean) =>
    (outgoing ? 0 : 2) + (targets.has(address.toLowerCase()) ? 0 : 1)
  // Permit2's allowances of the account, by token and spender.
  const permit2Approvals = new Map<
    string,
    { spender: Address; token: Address }
  >()
  const outgoingTransfers = new Map<
    string,
    { amount: bigint; currency: Address | null; recipient: Address }
  >()
  const tokens = new Map<string, Address>()
  const departed = new Set<string>()
  for (const log of logs) {
    const topic = log.topics[0]?.toLowerCase()
    const invalid = (kind: "allowance" | "balance") => {
      const kinds =
        unread.get(log.address) ?? new Set<"allowance" | "balance">()
      kinds.add(kind)
      unread.set(log.address, kinds)
    }
    // A readable owner or pair can rule out relevance even if the data
    // uses a different encoding. Missing indexed addresses cannot.
    if (
      topic === transferTopic ||
      topic === transferSingleTopic ||
      topic === transferBatchTopic
    ) {
      const offset = topic === transferTopic ? 1 : 2
      const from = topicAddress(log.topics[offset] ?? "0x")
      const to = topicAddress(log.topics[offset + 1] ?? "0x")
      if (!from || !to) {
        invalid("balance")
        continue
      }
      if (
        from.toLowerCase() !== normalizedAccount &&
        to.toLowerCase() !== normalizedAccount
      )
        continue
      const movement = direction(normalizedAccount, from, to)
      const recordTransfer = (tokenId: bigint, amount: bigint) => {
        transferCount++
        if (movement === "out") outgoingNfts++
        nftTransfers.push({
          amount: amount.toString(),
          collection: log.address,
          direction: movement,
          from,
          standard: topic === transferTopic ? "erc721" : "erc1155",
          to,
          tokenId: tokenId.toString()
        })
      }
      if (topic === transferTopic && log.topics.length === 3) {
        const amount = word(log.data)
        if (amount === null) {
          invalid("balance")
          continue
        }
        if (amount > 0n && movement === "out") {
          const currency =
            log.address.toLowerCase() === nativeTransferEmitter
              ? null
              : log.address
          if (
            currency === null &&
            to.toLowerCase() === sliceWalletEntryPoint.address.toLowerCase()
          )
            continue
          const asset = currency?.toLowerCase() ?? "native"
          outgoingTokens.add(asset)
          const key = `${currency?.toLowerCase() ?? "native"}:${to.toLowerCase()}`
          const existing = outgoingTransfers.get(key)
          if (existing !== undefined) {
            existing.amount += amount
          } else {
            outgoingTransfers.set(key, { amount, currency, recipient: to })
          }
        }
        if (log.address.toLowerCase() !== nativeTransferEmitter) {
          tokens.set(log.address.toLowerCase(), log.address)
        }
        continue
      }
      if (log.topics.length !== 4) {
        invalid("balance")
        continue
      }
      if (topic === transferTopic) {
        const tokenId = word(log.topics[3] as Hex)
        if (tokenId === null || log.data !== "0x") {
          invalid("balance")
          continue
        }
        const key = `${log.address.toLowerCase()}:${tokenId}`
        if (movement === "out") departed.add(key)
        if (movement === "in") departed.delete(key)
        recordTransfer(tokenId, 1n)
        continue
      }
      if (!topicAddress(log.topics[1] as Hex)) {
        invalid("balance")
        continue
      }
      try {
        if (topic === transferSingleTopic) {
          const [id, amount] = decodeAbiParameters(
            [{ type: "uint256" }, { type: "uint256" }],
            log.data
          )
          recordTransfer(id, amount)
          continue
        }
        const [tokenIds, amounts] = decodeAbiParameters(
          [{ type: "uint256[]" }, { type: "uint256[]" }],
          log.data
        )
        if (tokenIds.length !== amounts.length) {
          invalid("balance")
          continue
        }
        // Items in a batch share a priority. Only its first 64 can fit.
        const slots = maximumNftChangesPerKind
        const extra = Math.max(0, tokenIds.length - slots)
        transferCount += extra
        if (movement === "out") outgoingNfts += extra
        for (const [index, tokenId] of tokenIds.slice(0, slots).entries()) {
          const amount = amounts[index]
          if (amount === undefined) continue
          recordTransfer(tokenId, amount)
        }
      } catch {
        invalid("balance")
      }
      continue
    }
    const isPermit2 =
      log.address.toLowerCase() === permit2 &&
      (topic === permit2ApprovalTopic ||
        topic === permit2PermitTopic ||
        topic === permit2LockdownTopic)
    if (topic === approvalTopic || topic === approvalForAllTopic || isPermit2) {
      const owner = topicAddress(log.topics[1] ?? "0x")
      if (!owner) {
        invalid("allowance")
        continue
      }
      if (owner.toLowerCase() !== normalizedAccount) continue
    }
    if (topic === approvalForAllTopic && log.topics.length === 3) {
      const operator = topicAddress(log.topics[2] as Hex)
      const approved = word(log.data)
      if (
        operator === null ||
        approved === null ||
        (approved !== 0n && approved !== 1n)
      ) {
        invalid("allowance")
        continue
      }
      const key = `${log.address.toLowerCase()}:${operator.toLowerCase()}`
      if (approved === 1n) grantedOperators.add(key)
      nftApprovals.set(key, {
        approved: approved === 1n,
        collection: log.address,
        operator
      })
      continue
    }
    if (topic === approvalTopic && log.topics.length === 4) {
      const tokenId = word(log.topics[3] as Hex)
      const spender = topicAddress(log.topics[2] as Hex)
      if (!spender || tokenId === null || log.data !== "0x") {
        invalid("allowance")
        continue
      }
      const key = `${log.address.toLowerCase()}:${tokenId}`
      if (BigInt(spender) !== 0n) {
        const spenders = tokenSpenders.get(key) ?? new Set<Address>()
        spenders.add(spender)
        tokenSpenders.set(key, spenders)
      }
      nftTokenApprovals.set(key, {
        collection: log.address,
        tokenId
      })
      continue
    }
    if (
      (topic === depositTopic || topic === withdrawalTopic) &&
      log.topics.length === 2
    ) {
      if (
        topicAddress(log.topics[1] as Hex)?.toLowerCase() === normalizedAccount
      ) {
        tokens.set(log.address.toLowerCase(), log.address)
      }
      continue
    }
    if (
      topic === approvalForAllTopic ||
      (topic === approvalTopic && log.topics.length !== 3)
    )
      invalid("allowance")
    if (isPermit2) {
      let amount = 0n
      let pair: readonly [Address, Address] | null = null
      if (
        (topic === permit2ApprovalTopic || topic === permit2PermitTopic) &&
        log.topics.length === 4
      ) {
        const token = topicAddress(log.topics[2] as Hex)
        const spender = topicAddress(log.topics[3] as Hex)
        const limit = word(log.data.slice(0, 66) as Hex)
        if (
          limit === null ||
          limit >= 1n << 160n ||
          log.data.length !== (topic === permit2PermitTopic ? 194 : 130)
        )
          invalid("allowance")
        amount = limit ?? 0n
        pair = token === null || spender === null ? null : [token, spender]
      } else if (topic === permit2LockdownTopic && log.topics.length === 2) {
        try {
          pair = decodeAbiParameters(
            [{ type: "address" }, { type: "address" }],
            log.data
          )
        } catch {}
      }
      if (!pair) {
        invalid("allowance")
        continue
      }
      const [token, spender] = pair
      const key = `${token.toLowerCase()}:${spender.toLowerCase()}`
      recordLimit(permit2Limits, key, amount)
      permit2Approvals.set(key, {
        spender: getAddress(spender),
        token: getAddress(token)
      })
      tokens.set(token.toLowerCase(), getAddress(token))
      continue
    }
    if (topic !== approvalTopic || log.topics.length !== 3) continue
    const spender = topicAddress(log.topics[2] as Hex)
    const amount = word(log.data)
    if (spender === null || amount === null) {
      invalid("allowance")
      continue
    }
    const key = `${log.address.toLowerCase()}:${spender.toLowerCase()}`
    recordLimit(limits, key, amount)
    approvals.set(key, { spender, token: log.address })
    tokens.set(log.address.toLowerCase(), log.address)
  }
  if (nftTransfers.length > maximumNftChangesPerKind) {
    const rank = (t: SliceWalletNftTransfer) =>
      priority(t.collection, t.direction === "out")
    nftTransfers.sort((a, b) => rank(a) - rank(b))
    nftTransfers.length = maximumNftChangesPerKind
  }
  const operators = [...nftApprovals]
  const operatorRank = ([key, a]: (typeof operators)[number]) =>
    priority(a.collection, grantedOperators.has(key))
  const retained = new Map(
    operators
      .sort((a, b) => operatorRank(a) - operatorRank(b))
      .slice(0, maximumNftChangesPerKind)
  )
  const outgoingTransfersOmitted = Math.max(
    0,
    outgoingTransfers.size - maximumOutgoingTransfers
  )
  const outgoingChangesOmitted =
    outgoingTransfersOmitted +
    outgoingNfts -
    nftTransfers.filter((t) => t.direction === "out").length +
    operators
      .slice(maximumNftChangesPerKind)
      .filter(([key]) => grantedOperators.has(key)).length
  return {
    approvals,
    limits,
    permit2Limits,
    outgoingTokens,
    unread,
    departed,
    tokenSpenders,
    grantedOperators,
    outgoingChangesOmitted,
    nftApprovalsOmitted: nftApprovals.size - retained.size,
    nftApprovals: retained,
    nftTokenApprovals,
    nftTransfers,
    nftTransfersOmitted: transferCount - nftTransfers.length,
    permit2Approvals,
    outgoingTransfers: [...outgoingTransfers.values()]
      .sort((left, right) => {
        const leftCurrency = left.currency?.toLowerCase() ?? "native"
        const rightCurrency = right.currency?.toLowerCase() ?? "native"
        return (
          Number(
            targets.has(rightCurrency) ||
              targets.has(right.recipient.toLowerCase())
          ) -
            Number(
              targets.has(leftCurrency) ||
                targets.has(left.recipient.toLowerCase())
            ) ||
          leftCurrency.localeCompare(rightCurrency) ||
          left.recipient
            .toLowerCase()
            .localeCompare(right.recipient.toLowerCase())
        )
      })
      .slice(0, maximumOutgoingTransfers),
    outgoingTransfersOmitted,
    tokens
  }
}
