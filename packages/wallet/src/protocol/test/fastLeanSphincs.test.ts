import { describe, expect, test } from "bun:test"
import { type Hex, hexToBytes, keccak256, toHex } from "viem"
// What `@slicekit/wallet/protocol` resolves to.
import * as protocol from "../index"
import {
  SliceWalletLeanSphincsLoadError,
  verifySliceWalletLeanSphincs
} from "../leanSphincsLoader"
import { leanSphincs } from "../leanSphincsUtils"
import {
  generateSliceWalletSessionKey,
  signSliceWalletSessionKey,
  verifySliceWalletSessionKeyProof
} from "../sessionKey"
import { isFastTestLeanSphincsKey } from "./fastLeanSphincsSigner"
import { getTestLeanSphincsSigner } from "./testOwnerKey"

// The leanSPHINCS specification's known answer, as the contracts' tests hold it.
const known: { message: Hex; publicKey: Hex; signature: Hex } = await Bun.file(
  new URL(
    "../../../../contracts/wallet/test/fixtures/leanSphincs.json",
    import.meta.url
  )
).json()

describe.skipIf(process.env.SLICE_TEST_REAL_LEAN_SPHINCS === "1")(
  "the fast leanSPHINCS preload",
  () => {
    test("makes, signs and verifies its keys through every import of the loader", async () => {
      const key = await generateSliceWalletSessionKey()
      expect(isFastTestLeanSphincsKey(key.privateKey.subarray(32))).toBe(true)
      const signature = await signSliceWalletSessionKey({
        message: "proof",
        privateKey: key.privateKey,
        signer: key.publicKey
      })
      expect(
        await verifySliceWalletSessionKeyProof({
          message: "proof",
          publicKey: key.publicKey,
          signature
        })
      ).toBe(true)
      const signed = {
        message: keccak256(toHex("proof")),
        publicKey: protocol.readSliceWalletSessionSigner(key.publicKey)
          .publicKey,
        signature
      }
      for (const verify of [
        verifySliceWalletLeanSphincs,
        protocol.verifySliceWalletLeanSphincs
      ]) {
        expect(await verify(signed)).toBe(true)
        expect(await verify({ ...signed, message: keccak256("0x01") })).toBe(
          false
        )
      }
    })

    test("signs test owners' keys", () => {
      const seed = new Uint8Array(32).fill(1)
      expect(
        isFastTestLeanSphincsKey(getTestLeanSphincsSigner().publicKey(seed))
      ).toBe(true)
    })

    test("leaves every other key to the real signer", async () => {
      expect(await protocol.verifySliceWalletLeanSphincs(known)).toBe(true)
      const changed = hexToBytes(known.signature)
      changed[0] = (changed[0] ?? 0) ^ 1
      expect(
        await protocol.verifySliceWalletLeanSphincs({
          ...known,
          signature: toHex(changed)
        })
      ).toBe(false)
    })

    test("still loads WebAssembly a caller passes", async () => {
      // An empty module, as a Worker passing the wrong one would.
      const wasm = new WebAssembly.Module(
        Uint8Array.of(0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00)
      )
      await expect(leanSphincs.generateKey({ wasm })).rejects.toBeInstanceOf(
        SliceWalletLeanSphincsLoadError
      )
    })
  }
)
