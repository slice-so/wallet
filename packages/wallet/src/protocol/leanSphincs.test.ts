import { describe, expect, test } from "bun:test"
import { type Hex, hexToBytes, toHex } from "viem"
import {
  SliceWalletLeanSphincsLoadError,
  verifySliceWalletLeanSphincs
} from "./leanSphincsLoader"
import { leanSphincs } from "./leanSphincsUtils"

// The leanSPHINCS specification's known answer, as the contracts' tests hold it.
const known: { message: Hex; publicKey: Hex; signature: Hex } = await Bun.file(
  new URL(
    "../../../contracts/wallet/test/fixtures/leanSphincs.json",
    import.meta.url
  )
).json()

describe("leanSPHINCS verification", () => {
  test("accepts the specification's known answer", async () => {
    expect(await verifySliceWalletLeanSphincs(known)).toBe(true)
  })

  test("refuses a changed byte anywhere", async () => {
    const bytes = hexToBytes(known.signature)
    for (let index = 0; index < bytes.length; index += 97) {
      const changed = bytes.slice()
      changed[index] = (changed[index] ?? 0) ^ 1
      expect(
        await verifySliceWalletLeanSphincs({
          ...known,
          signature: toHex(changed)
        })
      ).toBe(false)
    }
  })

  test("throws, not false, where its signer can't load", async () => {
    // An empty module, as a Worker passing the wrong one would.
    const wasm = new WebAssembly.Module(
      Uint8Array.of(0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00)
    )
    await expect(
      verifySliceWalletLeanSphincs({ ...known, leanSphincs: { wasm } })
    ).rejects.toBeInstanceOf(SliceWalletLeanSphincsLoadError)
    await expect(
      leanSphincs.verify(hexToBytes(known.publicKey), {
        data: hexToBytes(known.message),
        signature: hexToBytes(known.signature),
        wasm
      })
    ).rejects.toBeInstanceOf(SliceWalletLeanSphincsLoadError)
  })

  test.each([
    ["a short signature", { signature: known.signature.slice(0, -2) as Hex }],
    ["a long signature", { signature: `${known.signature}00` as Hex }],
    ["a short key", { publicKey: known.publicKey.slice(0, -2) as Hex }],
    ["a short message", { message: known.message.slice(0, -2) as Hex }],
    ["no hex", { signature: "leanSPHINCS" as Hex }]
  ])("refuses %s without throwing", async (_name, change) => {
    expect(await verifySliceWalletLeanSphincs({ ...known, ...change })).toBe(
      false
    )
  })
})
