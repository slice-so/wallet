import { describe, expect, it } from "bun:test"
import { bytesToHex, hexToBytes, stringToBytes } from "viem"
import { generateSliceWalletP256KeyPair } from "./p256"
import {
  createSliceStoreManagementPolicyDescriptor,
  prepareSliceWalletExecutionGrant
} from "./protocol/execution"
import {
  generateSliceWalletSessionKey,
  signSliceWalletSessionKey,
  verifySliceWalletSessionKeyProof
} from "./protocol/sessionKey"

describe("connection-owned execution keys", () => {
  it("defaults to non-exportable browser keys; persisted keys require explicit opt-in", async () => {
    const browser = await generateSliceWalletP256KeyPair()
    expect(browser.privateKey.extractable).toBe(false)
    await expect(
      crypto.subtle.exportKey("pkcs8", browser.privateKey)
    ).rejects.toThrow()
    const exportable = await generateSliceWalletP256KeyPair(crypto, {
      extractable: true
    })
    const encoded = await crypto.subtle.exportKey(
      "pkcs8",
      exportable.privateKey
    )
    expect(encoded.byteLength).toBeGreaterThan(0)
    // A connection's key, which the API keeps sealed, signs after its round trip.
    const hosted = await generateSliceWalletSessionKey()
    const imported = hexToBytes(bytesToHex(hosted.privateKey))
    const message = stringToBytes("test-only execution-key round trip")
    expect(
      await verifySliceWalletSessionKeyProof({
        message,
        publicKey: hosted.publicKey,
        signature: await signSliceWalletSessionKey({
          message,
          privateKey: imported,
          signer: hosted.publicKey
        })
      })
    ).toBe(true)
  })
  it("binds proof of possession to the connection scope without changing first-party grants", async () => {
    const account = "0x1111111111111111111111111111111111111111"
    const key = await generateSliceWalletSessionKey()
    const input = {
      account,
      appOrigin: "https://id.slice.so",
      chainId: 8453,
      coSignerAddress: "0x3333333333333333333333333333333333333333",
      expiresAt: 1_900_000_000,
      grantKind: "management",
      nonce: `0x${"11".repeat(32)}`,
      publicKey: key.publicKey,
      policy: createSliceStoreManagementPolicyDescriptor({
        account,
        chainId: 8453,
        expiresAt: 1_900_000_000,
        operations: ["editProductMetadata"]
      })
    } as const
    const first = prepareSliceWalletExecutionGrant({
      ...input,
      connectionScope: "oauth:one:management"
    })
    const second = prepareSliceWalletExecutionGrant({
      ...input,
      connectionScope: "oauth:two:management"
    })
    const signature = await signSliceWalletSessionKey({
      message: first.message,
      privateKey: key.privateKey,
      signer: key.publicKey
    })
    expect(
      await verifySliceWalletSessionKeyProof({
        message: first.message,
        publicKey: key.publicKey,
        signature
      })
    ).toBe(true)
    expect(
      await verifySliceWalletSessionKeyProof({
        message: second.message,
        publicKey: key.publicKey,
        signature
      })
    ).toBe(false)
    expect(prepareSliceWalletExecutionGrant(input).message).not.toContain(
      "Connection Scope:"
    )
    expect(() =>
      prepareSliceWalletExecutionGrant({
        ...input,
        connectionScope: "oauth:one\nOrigin: evil"
      })
    ).toThrow()
  })
})
