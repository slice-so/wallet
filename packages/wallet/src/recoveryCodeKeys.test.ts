import { describe, expect, it } from "bun:test"
import { hkdfSync } from "node:crypto"
import { bytesToHex, getAddress, type Hex, hexToBytes, size } from "viem"
import {
  encodeSliceWalletSessionSigner,
  getSliceWalletRecoveryApprovalTypedData,
  getSliceWalletRecoveryGuardianId,
  getSliceWalletSignerId,
  readSliceWalletKeyApproval,
  recoverSliceWalletRecoveryApprovalSigner,
  sliceWalletLeanSphincsSignatureBytes,
  sliceWalletOwnerVerifiers
} from "./protocol/index"
import { getTestLeanSphincsSigner } from "./protocol/test/testOwnerKey"
import {
  createSliceWalletRecoveryCodeSigner,
  createSliceWalletRecoverySeed,
  deriveSliceWalletRecoveryLeanSphincsSeed
} from "./recoveryCodeKeys"

const recoverySeed =
  "0x0000000000000000000000000000000000000000000000000000000000000001"

/** HKDF-SHA-256 of the seed under `info`, with a zero salt, by Node's own code. */
const hkdf = (info: Uint8Array) =>
  bytesToHex(
    new Uint8Array(
      hkdfSync("sha256", hexToBytes(recoverySeed), new Uint8Array(32), info, 32)
    )
  )

const typedDataOf = (configuration: Hex) =>
  getSliceWalletRecoveryApprovalTypedData({
    configuration,
    operation: {
      callData: "0xe9ae5c53",
      nonce: (0x40n << 248n) | 1n,
      sender: getAddress("0x000000000000000000000000000000000000acc0")
    },
    permissionId: "0x5ec0e7ed",
    signerModule: "0x477c2f1670Efec2f150f196ee92017c192f97404"
  })
const typedData = typedDataOf(`0x${"cc".repeat(32)}`)

describe("a recovery code's key", () => {
  it("derives its leanSPHINCS seed from the code's seed by HKDF-SHA-256 under its label", async () => {
    const seed = await deriveSliceWalletRecoveryLeanSphincsSeed(recoverySeed)
    expect(bytesToHex(seed)).toBe(
      hkdf(new TextEncoder().encode("Slice ID recovery code: quantum-safe key"))
    )
    // The vector the code's seed 1 gives, for other implementations.
    expect(bytesToHex(seed)).toBe(
      "0xcedec10eaa11b4d039191d3e583260136f12b0e8d6b7b4969861105225c3dba3"
    )
  })

  it("refuses a seed that isn't 32 bytes", async () => {
    for (const seed of ["0x", "0x1234", `0x${"00".repeat(33)}`] as const)
      await expect(
        deriveSliceWalletRecoveryLeanSphincsSeed(seed)
      ).rejects.toThrow("seed")
  })

  it("makes a fresh 32-byte seed each time", () => {
    const seeds = new Set(
      Array.from({ length: 8 }, () => createSliceWalletRecoverySeed())
    )
    expect(seeds.size).toBe(8)
    for (const seed of seeds) expect(hexToBytes(seed)).toHaveLength(32)
  })

  it("is a guardian of its leanSPHINCS key alone, under the leanSPHINCS verifier", async () => {
    const leanSphincs = getTestLeanSphincsSigner()
    const signer = await createSliceWalletRecoveryCodeSigner({
      leanSphincs,
      recoverySeed
    })
    expect(signer.leanSphincsKey).toBe(
      bytesToHex(
        leanSphincs.publicKey(
          await deriveSliceWalletRecoveryLeanSphincsSeed(recoverySeed)
        )
      )
    )
    // The signer the guardian's id names: the verifier, then the key.
    const encoded = encodeSliceWalletSessionSigner(signer.leanSphincsKey)
    expect(encoded.slice(0, 42)).toBe(
      sliceWalletOwnerVerifiers.leanSphincs.toLowerCase()
    )
    expect(
      getSliceWalletRecoveryGuardianId({
        kind: "recovery-code",
        leanSphincs: signer.leanSphincsKey
      })
    ).toBe(getSliceWalletSignerId(encoded))
  })

  it("signs a recovery as one key approval of its leanSPHINCS key alone", async () => {
    const leanSphincs = getTestLeanSphincsSigner()
    const signer = await createSliceWalletRecoveryCodeSigner({
      leanSphincs,
      recoverySeed
    })
    const guardian = getSliceWalletRecoveryGuardianId({
      kind: "recovery-code",
      leanSphincs: signer.leanSphincsKey
    })
    const approval = await signer.approve(typedData)
    // One key approval (kind 1): the lone leanSPHINCS signer, then its one
    // signature of the typed data's hash; no secp256k1 or composite part.
    expect(approval.slice(0, 4)).toBe("0x01")
    const { signature, signer: signed } = readSliceWalletKeyApproval(approval)
    expect(signed).toBe(encodeSliceWalletSessionSigner(signer.leanSphincsKey))
    expect(size(signature)).toBe(sliceWalletLeanSphincsSignatureBytes)
    expect(
      await recoverSliceWalletRecoveryApprovalSigner({ approval, typedData })
    ).toBe(guardian)
    // Another configuration's typed data names no guardian.
    expect(
      await recoverSliceWalletRecoveryApprovalSigner({
        approval,
        typedData: typedDataOf(`0x${"dd".repeat(32)}`)
      })
    ).toBeNull()
  })

  it("refuses a signer of another leanSPHINCS variant than its verifier's", async () => {
    const leanSphincs = getTestLeanSphincsSigner()
    // Another variant's key size: refused before anything signs.
    await expect(
      createSliceWalletRecoveryCodeSigner({
        leanSphincs: {
          ...leanSphincs,
          publicKey: (seed) =>
            new Uint8Array([...leanSphincs.publicKey(seed), 0])
        },
        recoverySeed
      })
    ).rejects.toThrow("isn't the recovery code's variant")
    // Another variant's signature size: refused when it signs.
    const signer = await createSliceWalletRecoveryCodeSigner({
      leanSphincs: {
        ...leanSphincs,
        sign: (input) => leanSphincs.sign(input).slice(1)
      },
      recoverySeed
    })
    await expect(signer.approve(typedData)).rejects.toThrow(
      "isn't the recovery code's variant"
    )
  })
})
