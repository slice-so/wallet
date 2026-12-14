import { describe, expect, test } from "bun:test"
import {
  sliceWalletLeanSphincsKeyBytes,
  sliceWalletLeanSphincsSignatureBytes
} from "../leanSphincs"
import {
  createFastTestLeanSphincsSigner,
  isFastTestLeanSphincsKey
} from "./fastLeanSphincsSigner"

describe("fast test leanSPHINCS signer", () => {
  const signer = createFastTestLeanSphincsSigner()
  const seed = new Uint8Array(32).fill(7)
  const message = new Uint8Array(32).fill(9)

  test("derives deterministic 36-byte keys and 5,646-byte signatures", () => {
    const publicKey = signer.publicKey(seed)
    expect(publicKey).toHaveLength(sliceWalletLeanSphincsKeyBytes)
    expect(isFastTestLeanSphincsKey(publicKey)).toBe(true)
    expect(signer.publicKey(seed)).toEqual(publicKey)
    expect(signer.publicKey(new Uint8Array(32).fill(8))).not.toEqual(publicKey)

    const signature = signer.sign({ message, publicKey, seed })
    expect(signature).toHaveLength(sliceWalletLeanSphincsSignatureBytes)
    expect(signer.verify({ message, publicKey, signature })).toBe(true)
  })

  test("rejects mismatched keys, wrong messages, and any flipped signature byte", () => {
    const publicKey = signer.publicKey(seed)
    const otherKey = signer.publicKey(new Uint8Array(32).fill(8))
    const signature = signer.sign({ message, publicKey, seed })

    expect(() => signer.sign({ message, publicKey: otherKey, seed })).toThrow(
      "isn't the owner's"
    )

    expect(signer.verify({ message, publicKey: otherKey, signature })).toBe(
      false
    )
    expect(
      signer.verify({
        message: new Uint8Array(32).fill(10),
        publicKey,
        signature
      })
    ).toBe(false)

    for (const index of [0, 31, 64, 65, 1000, signature.length - 1]) {
      const tampered = signature.slice()
      tampered[index] = (tampered[index] ?? 0) ^ 1
      expect(signer.verify({ message, publicKey, signature: tampered })).toBe(
        false
      )
    }
  })
})
