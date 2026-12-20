import { describe, expect, test } from "bun:test"
import { bytesToHex, keccak256 } from "viem"
import { verifySliceWalletLeanSphincs } from "./leanSphincsLoader"
import { leanSphincs } from "./leanSphincsUtils"
import { useRealLeanSphincsSigner } from "./test/fastLeanSphincs"

// The real signer's own tests: they run on it, not the fast stand-in.
await useRealLeanSphincsSigner()

const { privateKey, publicKey } = await leanSphincs.generateKey()
const signature = await leanSphincs.sign(privateKey, "hello quantum")

describe("leanSPHINCS utils", () => {
  test("make a 72-byte private key holding its 40-byte public key", () => {
    expect(privateKey).toHaveLength(72)
    expect(publicKey).toHaveLength(40)
    expect(bytesToHex(privateKey.subarray(32))).toBe(bytesToHex(publicKey))
    expect(signature).toHaveLength(6772)
  })

  test("verify the signature of the data, and of nothing else", async () => {
    expect(
      await leanSphincs.verify(publicKey, { data: "hello quantum", signature })
    ).toBe(true)
    expect(
      await leanSphincs.verify(publicKey, {
        data: new TextEncoder().encode("hello quantum"),
        signature
      })
    ).toBe(true)
    expect(
      await leanSphincs.verify(publicKey, { data: "hello quantum!", signature })
    ).toBe(false)
    const other = new Uint8Array(publicKey)
    other[0] = (other[0] ?? 0) ^ 1
    expect(
      await leanSphincs.verify(other, { data: "hello quantum", signature })
    ).toBe(false)
    const altered = new Uint8Array(signature)
    altered[100] = (altered[100] ?? 0) ^ 1
    expect(
      await leanSphincs.verify(publicKey, {
        data: "hello quantum",
        signature: altered
      })
    ).toBe(false)
  })

  test("sign the keccak-256 hash the verifier contract is given", async () => {
    expect(
      await verifySliceWalletLeanSphincs({
        message: keccak256(new TextEncoder().encode("hello quantum")),
        publicKey: bytesToHex(publicKey),
        signature: bytesToHex(signature)
      })
    ).toBe(true)
  })

  test("sign with a signer compiled already, as Workers pass it", async () => {
    const wasm = await WebAssembly.compile(
      await Bun.file(
        new URL("../../lean-sphincs/signer.wasm", import.meta.url)
      ).arrayBuffer()
    )
    const keys = await leanSphincs.generateKey({ wasm })
    const signed = await leanSphincs.sign(keys.privateKey, "hello quantum", {
      wasm
    })
    expect(
      await leanSphincs.verify(keys.publicKey, {
        data: "hello quantum",
        signature: signed,
        wasm
      })
    ).toBe(true)
    expect(
      await leanSphincs.verify(keys.publicKey, {
        data: "hello quantum",
        signature: signed
      })
    ).toBe(true)
  })

  test("refuse a private key that isn't a seed and its public key", async () => {
    await expect(leanSphincs.sign(publicKey, "hello quantum")).rejects.toThrow(
      "72 bytes"
    )
    const mismatched = new Uint8Array(privateKey)
    mismatched[40] = (mismatched[40] ?? 0) ^ 1
    await expect(leanSphincs.sign(mismatched, "hello quantum")).rejects.toThrow(
      "isn't the owner's"
    )
  })

  // Workers resolve `#lean-sphincs-wasm` under `workerd`: no signer is
  // embedded there, and the first key made without `{ wasm }` says so.
  test("embed no signer on Workers", async () => {
    await expect(import("./leanSphincsWasm.workerd")).rejects.toThrow(
      "pass @slicekit/wallet/lean-sphincs/signer.wasm as { wasm }"
    )
  })
})
