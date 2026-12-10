import { describe, expect, it } from "bun:test"
import { getSliceWalletPasskeyCode } from "./passkeyCode"

describe("getSliceWalletPasskeyCode", () => {
  // An owner's key: a passkey's, then a leanSPHINCS key.
  const publicKey =
    `0x04${"11".repeat(32)}${"22".repeat(32)}${"33".repeat(36)}` as const

  it("encodes the first 80 SHA-256 bits in Crockford base32", () => {
    // SHA-256: 3322cd6235036b90fd93…; its first ten bytes encode below.
    expect(getSliceWalletPasskeyCode(publicKey)).toBe("6CHC-TRHN-0DNS-1ZCK")
    expect(
      getSliceWalletPasskeyCode(publicKey.toUpperCase() as `0x${string}`)
    ).toBe("6CHC-TRHN-0DNS-1ZCK")
  })

  it("gives the same key the same code and another key a different code", () => {
    expect(getSliceWalletPasskeyCode(publicKey)).toBe(
      getSliceWalletPasskeyCode(publicKey)
    )
    expect(getSliceWalletPasskeyCode(`0x04${"33".repeat(100)}`)).not.toBe(
      getSliceWalletPasskeyCode(publicKey)
    )
  })

  it("refuses a key outside the uncompressed P-256 encoding", () => {
    expect(() => getSliceWalletPasskeyCode("0x04")).toThrow(
      "Expected an uncompressed P-256 passkey public key."
    )
    expect(() => getSliceWalletPasskeyCode(`0x02${"11".repeat(64)}`)).toThrow()
  })
})
