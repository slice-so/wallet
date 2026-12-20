import { describe, expect, test } from "bun:test"
import { bytesToHex, type Hex, hexToBytes } from "viem"
import { verifySliceWalletLeanSphincs } from "./leanSphincsLoader"
import {
  createSliceWalletLeanSphincsSigner,
  deriveSliceWalletLeanSphincsSeed,
  getSliceWalletOwnerPrfInput,
  isSliceWalletPasskeySecretDerived,
  sliceWalletLeanSphincsPrfInput,
  sliceWalletRecoveryGuardianPrfInput
} from "./leanSphincsSigner"

const vectors = (await Bun.file(
  new URL(
    "../../../contracts/wallet/test/fixtures/leanSphincs.json",
    import.meta.url
  )
).json()) as { message: Hex; publicKey: Hex; seed: Hex; signature: Hex }
const signer = await createSliceWalletLeanSphincsSigner(
  await Bun.file(
    new URL("../../lean-sphincs/signer.wasm", import.meta.url)
  ).arrayBuffer()
)

describe("leansphincs-rs's leanSPHINCS signer", () => {
  test("gives the specification's key and signature for its seed", () => {
    const { message, publicKey, seed, signature } = vectors
    expect(bytesToHex(signer.publicKey(hexToBytes(seed)))).toBe(publicKey)
    expect(
      bytesToHex(
        signer.sign({
          message: hexToBytes(message),
          publicKey: hexToBytes(publicKey),
          seed: hexToBytes(seed)
        })
      )
    ).toBe(signature)
  })

  test("signs what the verifier accepts, and nothing under another key", async () => {
    const seed = new Uint8Array(32).fill(7)
    const publicKey = signer.publicKey(seed)
    const message = new Uint8Array(32).fill(9)
    const signature = bytesToHex(signer.sign({ message, publicKey, seed }))
    expect(
      await verifySliceWalletLeanSphincs({
        message: bytesToHex(message),
        publicKey: bytesToHex(publicKey),
        signature
      })
    ).toBe(true)
    expect(() =>
      signer.sign({ message, publicKey: new Uint8Array(40), seed })
    ).toThrow("isn't the owner's")
  })

  test("derives one seed a PRF output, the same each time", async () => {
    const output = new Uint8Array(32).fill(1)
    const first = await deriveSliceWalletLeanSphincsSeed(output)
    expect(first).toHaveLength(32)
    expect(await deriveSliceWalletLeanSphincsSeed(output)).toEqual(first)
    expect(
      await deriveSliceWalletLeanSphincsSeed(new Uint8Array(32).fill(2))
    ).not.toEqual(first)
  })

  // Every owner's and guardian's leanSPHINCS key derives from these: a change
  // to any of them gives every passkey another key.
  test("pins the PRF inputs, and the seed and key a PRF output gives", async () => {
    const decode = (input: Uint8Array) => new TextDecoder().decode(input)
    expect(decode(sliceWalletLeanSphincsPrfInput)).toBe(
      "Slice ID leanSPHINCS v1"
    )
    expect(decode(sliceWalletRecoveryGuardianPrfInput)).toBe(
      "Slice ID recovery contact: quantum-safe key"
    )
    const seed = await deriveSliceWalletLeanSphincsSeed(
      new Uint8Array(32).fill(1)
    )
    expect(bytesToHex(seed)).toBe(
      "0x6720b66ec0236337f57871872daa30b6c8ff479d5e5a9c766ba6b059c3fce9ad"
    )
    expect(bytesToHex(signer.publicKey(seed))).toBe(
      "0xb92d5710365b8ba3c28439cc1b97a46660411f9544327b60a4efe57e8dca8d519dc3efb03b7fce36"
    )
  })

  test("signs and derives only for a verifier Slice knows", async () => {
    const unknown = "0x000000000000000000000000000000000000dEaD"
    const wasm = await Bun.file(
      new URL("../../lean-sphincs/signer.wasm", import.meta.url)
    ).arrayBuffer()
    await expect(
      createSliceWalletLeanSphincsSigner(wasm, unknown)
    ).rejects.toThrow("No leanSPHINCS verifier Slice knows")
    await expect(
      deriveSliceWalletLeanSphincsSeed(new Uint8Array(32).fill(1), unknown)
    ).rejects.toThrow("No leanSPHINCS verifier Slice knows")
  })

  test("asks an owner's passkey for its key's salt where it carries one, and the owners' input where it carries none", () => {
    const salt = `0x${"5a".repeat(32)}` as const
    expect(bytesToHex(getSliceWalletOwnerPrfInput(salt))).toBe(salt)
    expect(getSliceWalletOwnerPrfInput("0x")).toBe(
      sliceWalletLeanSphincsPrfInput
    )
    expect(() => getSliceWalletOwnerPrfInput("0x01")).toThrow(
      "An owner's salt is 32 bytes."
    )
  })
})

describe("isSliceWalletPasskeySecretDerived", () => {
  /** A creation's response whose authenticator data names `aaguid`. */
  const created = (aaguid: Hex, flags = 0x45) => ({
    response: {
      getAuthenticatorData: () =>
        new Uint8Array([
          ...new Uint8Array(32).fill(7),
          flags,
          0,
          0,
          0,
          0,
          ...hexToBytes(aaguid),
          0,
          1,
          9
        ]).buffer
    } as never
  })

  test("refuses each Nitrokey whose secret is its private key's", () => {
    for (const aaguid of [
      "0xec99db19cd1f4c06a2a9940f17a6a30b",
      "0x2cd2f727f6ca44da8f485c2e5da000a2",
      "0x9a03e5374cbe4a01b2e2242e0dd9a59b"
    ] as const)
      expect(isSliceWalletPasskeySecretDerived(created(aaguid))).toBe(true)
  })

  test("passes other authenticators and creations that name none", () => {
    // Google Password Manager stores a random secret when creation asks for
    // PRF, as Slice ID's always does.
    expect(
      isSliceWalletPasskeySecretDerived(
        created("0xea9b8d664d011d213ceab6b48cb575d4")
      )
    ).toBe(false)
    expect(
      isSliceWalletPasskeySecretDerived(
        created("0x00000000000000000000000000000000")
      )
    ).toBe(false)
    // No attested credential data (AT unset), so no AAGUID to read.
    expect(
      isSliceWalletPasskeySecretDerived(
        created("0xec99db19cd1f4c06a2a9940f17a6a30b", 0x05)
      )
    ).toBe(false)
    expect(isSliceWalletPasskeySecretDerived({})).toBe(false)
    expect(isSliceWalletPasskeySecretDerived({ response: {} as never })).toBe(
      false
    )
  })
})
