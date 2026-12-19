import { describe, expect, test } from "bun:test"
import type { Address, Hex } from "viem"
import { hashSliceWalletSessionProposal } from "./p256Server"

const proposal = {
  account: "0x1111111111111111111111111111111111111111" as Address,
  callData: "0x123456" as Hex,
  chainId: 8453,
  maxAccountFee: 10n ** 15n,
  nonce: 42n,
  permissionId: "0xdeadbeef" as Hex,
  validUntil: 2_000_000_000
}

describe("co-signed session proposal fingerprint", () => {
  test("matches a stable regression vector", () => {
    // The domain uses the manifest's deterministic CosignedSessionSigner
    // ("CosignedSessionSigner", "0.0.1", at 0x33aDD4…9F9c40 on Base); the vector
    // was cross-checked against the contract's PROPOSAL_TYPEHASH, encoded by
    // hand with `cast`.
    expect(hashSliceWalletSessionProposal(proposal)).toBe(
      "0x7947c1b28b24fa35b3f4032eafd2abf9b174f7f7665658f3e8f3c54c649b1835"
    )
  })

  test("changes when any authorization field changes", () => {
    const fingerprint = hashSliceWalletSessionProposal(proposal)
    const mutations = [
      {
        ...proposal,
        account: "0x2222222222222222222222222222222222222222" as Address
      },
      { ...proposal, callData: "0x123457" as Hex },
      { ...proposal, chainId: 10 },
      { ...proposal, maxAccountFee: proposal.maxAccountFee + 1n },
      { ...proposal, nonce: 43n },
      { ...proposal, permissionId: "0xdeadbe00" as Hex },
      { ...proposal, validUntil: proposal.validUntil + 1 }
    ]

    for (const mutation of mutations) {
      expect(hashSliceWalletSessionProposal(mutation)).not.toBe(fingerprint)
    }
  })
})
