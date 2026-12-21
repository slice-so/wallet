import { expect, test } from "bun:test"
import { hkdfSync } from "node:crypto"
import { bytesToHex, type Hex } from "viem"
import { getTestLeanSphincsSigner } from "./protocol/test/testOwnerKey"
import {
  createSliceWalletRecoveryPhrase,
  deriveSliceWalletRecoveryPhraseSeed
} from "./recoveryPhrase"
import { lookupSliceWalletRecoveryPhraseAccounts } from "./recoveryRuntime/walletLookup"

const words = `${"abandon ".repeat(23)}art`
test("derives the guardian seed from 32 bytes of BIP-39 entropy at a big-endian position", async () => {
  const phrase = createSliceWalletRecoveryPhrase()
  expect(phrase.split(" ")).toHaveLength(24)
  expect(await deriveSliceWalletRecoveryPhraseSeed(phrase, 0)).not.toBe(
    await deriveSliceWalletRecoveryPhraseSeed(phrase, 1)
  )
  const expected = hkdfSync(
    "sha256",
    new Uint8Array(32),
    new Uint8Array(32),
    Buffer.concat([
      Buffer.from("Slice ID recovery phrase: account seed v1"),
      Buffer.from([1, 2, 3, 4])
    ]),
    32
  )
  expect(await deriveSliceWalletRecoveryPhraseSeed(words, 0x01020304)).toBe(
    bytesToHex(new Uint8Array(expected))
  )
  for (const invalid of [
    "abandon ".repeat(24),
    `${"abandon ".repeat(11)}about`,
    `${words} art`
  ])
    await expect(
      deriveSliceWalletRecoveryPhraseSeed(invalid, 0)
    ).rejects.toThrow()
  for (const index of [-1, 0x100000000, 1.1])
    await expect(
      deriveSliceWalletRecoveryPhraseSeed(words, index)
    ).rejects.toThrow()
})

test("stops a phrase search after 20 unused guardians and never sends its words or seeds", async () => {
  const guardians = new Set<Hex>()
  const requests: string[] = []
  const result = await lookupSliceWalletRecoveryPhraseAccounts({
    phrase: words,
    chainId: 8453,
    leanSphincs: getTestLeanSphincsSigner(),
    fetch: Object.assign(
      async (_url: URL, init: RequestInit) => {
        const body = String(init.body)
        requests.push(body)
        const { guardianAddress, signature } = JSON.parse(body) as {
          guardianAddress: Hex
          signature?: Hex
        }
        guardians.add(guardianAddress)
        return Response.json(
          signature
            ? { accounts: [] }
            : {
                challenge: `0x${"22".repeat(32)}`,
                issuedAt: new Date().toISOString()
              }
        )
      },
      { preconnect: fetch.preconnect }
    ) as typeof fetch
  })
  expect(result).toEqual([])
  expect(guardians.size).toBe(20)
  expect(requests.length).toBe(40)
  expect(requests.join("")).not.toContain(words)
  expect(requests.join("")).not.toContain(
    await deriveSliceWalletRecoveryPhraseSeed(words, 0)
  )
})
