import { describe, expect, test } from "bun:test"
import {
  type Address,
  bytesToHex,
  concat,
  getAddress,
  type Hex,
  hexToBytes,
  keccak256,
  maxUint128,
  size,
  slice,
  stringToBytes,
  toHex
} from "viem"
import {
  resolveSliceWalletDeploymentProfile,
  sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
} from "./kernel/deploymentProfiles"
import { sliceWalletLeanSphincsSignatureBytes } from "./leanSphincs"
import { createSliceWalletLeanSphincsSigner } from "./leanSphincsSigner"
import { leanSphincs } from "./leanSphincsUtils"
import { getSliceWalletSignerId, sliceWalletOwnerVerifiers } from "./ownerKey"
import {
  encodeSliceWalletSessionProposal,
  hashSliceWalletSessionProposal
} from "./p256Server"
import {
  encodeSliceWalletCosignedSessionSignature,
  encodeSliceWalletSessionSigner,
  generateSliceWalletSessionKey,
  getSliceWalletAppGrantStubSignature,
  getSliceWalletAppGrantVerificationGas,
  getSliceWalletCosignedSessionStubSignature,
  getSliceWalletCosignedSessionVerificationGas,
  getSliceWalletSessionSignerId,
  readSliceWalletSessionSigner,
  signSliceWalletSessionKey,
  verifySliceWalletSessionKeyProof,
  verifySliceWalletSessionSignature
} from "./sessionKey"
import type { SliceWalletLeanSphincsRunner } from "./types/leanSphincs"

const key = await generateSliceWalletSessionKey()
const proposal = {
  account: "0x1000000000000000000000000000000000000001" as Address,
  callData: "0x12345678" as Hex,
  chainId: 8453,
  maxAccountFee: 10n ** 15n,
  nonce: 7n,
  permissionId: "0xa1b2c3d4" as Hex,
  validUntil: 1_900_000_000
}

describe("a co-signed key's signer", () => {
  test("is the leanSPHINCS verifier, then the key, lowercase; its id the contract's", () => {
    const publicKey = `0x${"AB".repeat(32)}` as Hex
    const signer = encodeSliceWalletSessionSigner(publicKey)
    expect(size(signer)).toBe(52)
    expect(signer).toBe(signer.toLowerCase() as Hex)
    expect(slice(signer, 0, 20)).toBe(
      sliceWalletOwnerVerifiers.leanSphincs.toLowerCase() as Hex
    )
    expect(readSliceWalletSessionSigner(signer)).toEqual({
      publicKey: publicKey.toLowerCase() as Hex,
      verifier: sliceWalletOwnerVerifiers.leanSphincs
    })
    // The low 20 bytes of the signer's keccak, as CosignedSessionSigner keeps it.
    expect(getSliceWalletSignerId(signer).toLowerCase()).toBe(
      slice(keccak256(signer), 12)
    )
    // A checkout, store-management and app grant key's id alike.
    expect(getSliceWalletSessionSignerId(signer)).toBe(
      getSliceWalletSignerId(signer)
    )
  })

  test("refuses a key of another size, another verifier and a P-256 key", () => {
    expect(() =>
      encodeSliceWalletSessionSigner(`0x${"ab".repeat(33)}`)
    ).toThrow("32 bytes")
    for (const signer of [
      concat([`0x${"99".repeat(20)}`, `0x${"ab".repeat(32)}`]),
      `0x04${"11".repeat(64)}`,
      `0x${"ab".repeat(52)}`
    ] as Hex[]) {
      expect(() => readSliceWalletSessionSigner(signer)).toThrow(
        "leanSPHINCS key under its verifier"
      )
      expect(() => getSliceWalletSessionSignerId(signer)).toThrow()
    }
  })

  test("makes a 64-byte private key holding the key its signer names", () => {
    expect(key.privateKey).toHaveLength(64)
    expect(bytesToHex(key.privateKey.subarray(32))).toBe(
      readSliceWalletSessionSigner(key.publicKey).publicKey
    )
    expect(key.signerId).toBe(getSliceWalletSignerId(key.publicKey))
  })
})

describe("a co-signed key's signatures", () => {
  test("prove the key over a message's keccak-256, and over nothing else", async () => {
    const message = "slice.wallet-execution.grant"
    const signature = await signSliceWalletSessionKey({
      message,
      privateKey: key.privateKey,
      signer: key.publicKey
    })
    expect(size(signature)).toBe(sliceWalletLeanSphincsSignatureBytes)
    for (const proven of [message, stringToBytes(message)])
      await expect(
        verifySliceWalletSessionKeyProof({
          message: proven,
          publicKey: key.publicKey,
          signature
        })
      ).resolves.toBe(true)
    const other = await generateSliceWalletSessionKey()
    for (const [publicKey, proven, signed] of [
      [key.publicKey, `${message}!`, signature],
      [other.publicKey, message, signature],
      [key.publicKey, message, "0x1234"],
      [key.publicKey, message, "not hex"]
    ] as const)
      await expect(
        verifySliceWalletSessionKeyProof({
          message: proven,
          publicKey: publicKey as Hex,
          signature: signed as Hex
        })
      ).resolves.toBe(false)
  })

  test("sign a proposal's EIP-712 encoding, whose keccak is the hash the contract checks", async () => {
    const encoded = encodeSliceWalletSessionProposal(proposal)
    const hash = hashSliceWalletSessionProposal(proposal)
    expect(keccak256(encoded)).toBe(hash)
    const signature = await signSliceWalletSessionKey({
      message: hexToBytes(encoded),
      privateKey: key.privateKey,
      signer: key.publicKey
    })
    expect(
      verifySliceWalletSessionSignature({
        hash,
        signature,
        signer: key.publicKey
      })
    ).toBe(true)
    // The fee ceiling is part of what the key signs.
    expect(
      verifySliceWalletSessionSignature({
        hash: hashSliceWalletSessionProposal({
          ...proposal,
          maxAccountFee: proposal.maxAccountFee + 1n
        }),
        signature,
        signer: key.publicKey
      })
    ).toBe(false)
    // A signer under another verifier is no session key's.
    expect(
      verifySliceWalletSessionSignature({
        hash,
        signature,
        signer: concat([`0x${"99".repeat(20)}`, slice(key.publicKey, 20)])
      })
    ).toBe(false)
  })

  test("sign in a runner, as Slice ID's signer frame does in its worker", async () => {
    const signer = await createSliceWalletLeanSphincsSigner(
      await Bun.file(
        new URL("../../lean-sphincs/signer.wasm", import.meta.url)
      ).arrayBuffer()
    )
    const calls: string[] = []
    const signed: Uint8Array[] = []
    const runner: SliceWalletLeanSphincsRunner = {
      publicKey: async (seed) => {
        calls.push("publicKey")
        return signer.publicKey(seed)
      },
      sign: async (input) => {
        calls.push("sign")
        signed.push(input.message)
        return signer.sign(input)
      }
    }
    const made = await generateSliceWalletSessionKey({ runner })
    const signature = await signSliceWalletSessionKey({
      leanSphincs: { runner },
      message: "proof",
      privateKey: made.privateKey,
      signer: made.publicKey
    })
    expect(calls).toEqual(["publicKey", "sign"])
    // The runner is given the message's keccak-256.
    expect(bytesToHex(signed[0] ?? new Uint8Array())).toBe(
      keccak256(stringToBytes("proof"))
    )
    await expect(
      verifySliceWalletSessionKeyProof({
        message: "proof",
        publicKey: made.publicKey,
        signature
      })
    ).resolves.toBe(true)
  })
})

describe("CosignedSessionSigner's signature", () => {
  test("is the signer, length first, its signature, the co-signature, the deadline and the fee ceiling", () => {
    const sessionSignature = toHex(
      new Uint8Array(sliceWalletLeanSphincsSignatureBytes).fill(0x11)
    )
    const coSignature = `0x${"22".repeat(65)}` as Hex
    const encoded = encodeSliceWalletCosignedSessionSignature({
      coSignature,
      maxAccountFee: proposal.maxAccountFee,
      sessionSignature,
      signer: key.publicKey,
      validUntil: proposal.validUntil
    })
    expect(size(encoded)).toBe(7_881)
    expect(slice(encoded, 0, 2)).toBe(toHex(52, { size: 2 }))
    expect(slice(encoded, 2, 54)).toBe(key.publicKey)
    expect(slice(encoded, 54, 7_794)).toBe(sessionSignature)
    expect(slice(encoded, 7_794, 7_859)).toBe(coSignature)
    expect(slice(encoded, 7_859, 7_865)).toBe(
      toHex(proposal.validUntil, { size: 6 })
    )
    expect(slice(encoded, 7_865)).toBe(
      toHex(proposal.maxAccountFee, { size: 16 })
    )
  })

  test("has a stub of its size, under a signer no key installs, admitting any fee", () => {
    const stub = getSliceWalletCosignedSessionStubSignature()
    expect(size(stub)).toBe(7_881)
    // The verifier, so an estimate's top-up is its check's; then a key no one holds.
    expect(slice(stub, 2, 54)).toBe(
      concat([
        sliceWalletOwnerVerifiers.leanSphincs,
        toHex(1n, { size: 32 })
      ]).toLowerCase() as Hex
    )
    expect(slice(stub, 7_865)).toBe(toHex(maxUint128, { size: 16 }))
    // Hash bytes where the signature goes, nonzero as a real one's mostly are.
    expect(slice(stub, 54, 86)).toBe(
      keccak256(stringToBytes("Slice co-signed session key stub"))
    )
  })
})

describe("a session key's verifier", () => {
  test("sizes its stubs and the gas its check adds", () => {
    expect(
      getSliceWalletCosignedSessionStubSignature(
        sliceWalletOwnerVerifiers.leanSphincs
      )
    ).toBe(getSliceWalletCosignedSessionStubSignature())
    expect(
      size(
        getSliceWalletAppGrantStubSignature(
          sliceWalletOwnerVerifiers.leanSphincs
        )
      )
    ).toBe(1 + 2 + 52 + 2 + sliceWalletLeanSphincsSignatureBytes)
    expect(
      getSliceWalletCosignedSessionVerificationGas(
        sliceWalletOwnerVerifiers.leanSphincs
      )
    ).toBe(170_000n)
    expect(
      getSliceWalletAppGrantVerificationGas(
        sliceWalletOwnerVerifiers.leanSphincs
      )
    ).toBe(160_000n)
  })

  test("is the one its key signs under, the one its signer names", async () => {
    const verifier = getAddress(
      resolveSliceWalletDeploymentProfile(
        sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
      ).addresses.leanSphincsVerifier
    )
    expect(verifier).not.toBe(sliceWalletOwnerVerifiers.leanSphincs)
    const own = await createSliceWalletLeanSphincsSigner(
      await Bun.file(
        new URL("../../lean-sphincs/signer.wasm", import.meta.url)
      ).arrayBuffer(),
      verifier
    )
    const asked: Address[] = []
    const runner: SliceWalletLeanSphincsRunner = {
      publicKey: async (seed) => own.publicKey(seed),
      sign: async ({ verifier: named, ...input }) => {
        asked.push(named)
        return own.sign(input)
      }
    }
    const made = await leanSphincs.generateKey({ verifier })
    const signer = encodeSliceWalletSessionSigner(
      bytesToHex(made.publicKey),
      verifier
    )
    const signature = await signSliceWalletSessionKey({
      leanSphincs: { runner },
      message: "proof",
      privateKey: made.privateKey,
      signer
    })
    expect(asked).toEqual([verifier])
    await expect(
      verifySliceWalletSessionKeyProof({
        message: "proof",
        publicKey: signer,
        signature
      })
    ).resolves.toBe(true)
    // A private key that doesn't hold the signer's key signs nothing for it.
    await expect(
      signSliceWalletSessionKey({
        message: "proof",
        privateKey: key.privateKey,
        signer
      })
    ).rejects.toThrow("doesn't hold the signer's key")
  })

  test("is one Slice knows, or nothing is made under it", async () => {
    const unknown = `0x${"99".repeat(20)}` as Address
    for (const make of [
      getSliceWalletCosignedSessionStubSignature,
      getSliceWalletCosignedSessionVerificationGas,
      getSliceWalletAppGrantStubSignature,
      getSliceWalletAppGrantVerificationGas
    ])
      expect(() => make(unknown)).toThrow("no leanSPHINCS verifier")
    const message = "slice.wallet-execution.grant"
    const signature = await signSliceWalletSessionKey({
      message,
      privateKey: key.privateKey,
      signer: key.publicKey
    })
    expect(
      await verifySliceWalletSessionKeyProof({
        message,
        publicKey: concat([unknown, slice(key.publicKey, 20)]),
        signature
      })
    ).toBe(false)
  })
})
