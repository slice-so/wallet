import { describe, expect, test } from "bun:test"
import { bytesToHex, hexToBytes, keccak256, toHex } from "viem"
import { sliceWalletLeanSphincsCurrentVerifier } from "../leanSphincs"
import {
  loadLeanSphincsSigner,
  verifySliceWalletLeanSphincs
} from "../leanSphincsLoader"
import { useRealLeanSphincsSigner } from "./fastLeanSphincs"
import {
  createFastTestLeanSphincsSigner,
  isFastTestLeanSphincsKey
} from "./fastLeanSphincsSigner"
import { getTestLeanSphincsSigner } from "./testOwnerKey"

// A stand-in key and its valid stand-in signature, made before the switch.
const standIn = createFastTestLeanSphincsSigner()
const seed = new Uint8Array(32).fill(5)
const message = hexToBytes(keccak256(toHex("a stand-in signature")))
const standInKey = standIn.publicKey(seed)
const standInSignature = standIn.sign({
  message,
  publicKey: standInKey,
  seed
})

await useRealLeanSphincsSigner()

describe("a test file that asks for the real leanSPHINCS signer", () => {
  test("makes, signs and verifies real keys through the loader and test owners", async () => {
    const signer = await loadLeanSphincsSigner(
      sliceWalletLeanSphincsCurrentVerifier
    )
    const publicKey = signer.publicKey(seed)
    expect(isFastTestLeanSphincsKey(publicKey)).toBe(false)
    expect(
      isFastTestLeanSphincsKey(getTestLeanSphincsSigner().publicKey(seed))
    ).toBe(false)
    const signature = signer.sign({ message, publicKey, seed })
    expect(
      await verifySliceWalletLeanSphincs({
        message: bytesToHex(message),
        publicKey: bytesToHex(publicKey),
        signature: bytesToHex(signature)
      })
    ).toBe(true)
  })

  test("refuses the stand-in's key and its own valid signature", async () => {
    expect(
      standIn.verify({
        message,
        publicKey: standInKey,
        signature: standInSignature
      })
    ).toBe(true)
    expect(
      await verifySliceWalletLeanSphincs({
        message: bytesToHex(message),
        publicKey: bytesToHex(standInKey),
        signature: bytesToHex(standInSignature)
      })
    ).toBe(false)
  })
})
