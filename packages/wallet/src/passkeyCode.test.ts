import { describe, expect, it } from "bun:test"
import { getSliceWalletPasskeyCode } from "./passkeyCode"

describe("getSliceWalletPasskeyCode", () => {
  // An owner's key: a passkey's, then a leanSPHINCS key.
  const publicKey =
    `0x04${"11".repeat(32)}${"22".repeat(32)}${"33".repeat(40)}` as const

  it("encodes the first 80 SHA-256 bits in Crockford base32", () => {
    // SHA-256: 86e1f0d95ee1ba9a34cb…; its first ten bytes encode below.
    expect(getSliceWalletPasskeyCode(publicKey)).toBe("GVGZ-1PAY-W6X9-MD6B")
    expect(
      getSliceWalletPasskeyCode(publicKey.toUpperCase() as `0x${string}`)
    ).toBe("GVGZ-1PAY-W6X9-MD6B")
  })

  it("gives the same key the same code and another key a different code", () => {
    expect(getSliceWalletPasskeyCode(publicKey)).toBe(
      getSliceWalletPasskeyCode(publicKey)
    )
    expect(getSliceWalletPasskeyCode(`0x04${"33".repeat(104)}`)).not.toBe(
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
