import { describe, expect, test } from "bun:test"
import { type Address, concat, type Hex, keccak256, slice, toHex } from "viem"
import {
  encodeSliceWalletCompositeKey,
  getSliceWalletCompositeKeyId
} from "./compositeKey"
import {
  sliceWalletKernelV4Ep09R1DeploymentProfileId,
  sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
} from "./kernel/deploymentProfiles"
import {
  encodeSliceWalletOwnerKey,
  getSliceWalletOwnerCompositeKey,
  getSliceWalletOwnerId,
  getSliceWalletOwnerSigner,
  getSliceWalletOwnerVerifiers,
  isSliceWalletOwnerKeyUnder,
  readSliceWalletOwnerKey,
  readSliceWalletOwnerSigner,
  sliceWalletOwnerKeyPattern,
  sliceWalletOwnerVerifiers
} from "./ownerKey"

const passkey = concat(["0x04", keccak256(toHex("x")), keccak256(toHex("y"))])
const leanSphincs = keccak256(toHex("leanSPHINCS key"))
const salt = keccak256(toHex("salt"))
const r1 = getSliceWalletOwnerVerifiers(
  sliceWalletKernelV4Ep09R1DeploymentProfileId
)

describe("an owner's key", () => {
  test("under r1's verifiers with no salt is its passkey's then its leanSPHINCS key, and its signer names r1's verifiers", () => {
    const publicKey = encodeSliceWalletOwnerKey({ leanSphincs, passkey })
    expect(publicKey).toBe(concat([passkey, leanSphincs]))
    expect(sliceWalletOwnerKeyPattern.test(publicKey)).toBe(true)
    expect(readSliceWalletOwnerKey(publicKey)).toEqual({
      leanSphincs,
      passkey,
      salt: "0x",
      verifiers: r1
    })
    const key = encodeSliceWalletCompositeKey({
      members: [
        concat([r1.passkey, slice(passkey, 1)]),
        concat([r1.leanSphincs, leanSphincs])
      ],
      threshold: 2
    })
    expect(getSliceWalletOwnerCompositeKey(publicKey)).toBe(key)
    expect(getSliceWalletOwnerSigner(publicKey)).toBe(
      concat([r1.composite, key]).toLowerCase() as Hex
    )
    expect(getSliceWalletOwnerId(publicKey)).toBe(
      getSliceWalletCompositeKeyId(key, r1.composite)
    )
    expect(
      readSliceWalletOwnerSigner(getSliceWalletOwnerSigner(publicKey))
    ).toBe(publicKey)
  })

  test("with a salt is its signer, which reads back to its parts and is another owner", () => {
    const plain = encodeSliceWalletOwnerKey({ leanSphincs, passkey })
    const salted = encodeSliceWalletOwnerKey({ leanSphincs, passkey, salt })
    expect(salted).toBe(getSliceWalletOwnerSigner(salted))
    expect(sliceWalletOwnerKeyPattern.test(salted)).toBe(true)
    expect(readSliceWalletOwnerKey(salted)).toEqual({
      leanSphincs,
      passkey,
      salt,
      verifiers: sliceWalletOwnerVerifiers
    })
    expect(readSliceWalletOwnerSigner(salted)).toBe(salted)
    expect(getSliceWalletOwnerId(salted)).not.toBe(getSliceWalletOwnerId(plain))
  })

  test("under a later profile's leanSPHINCS verifier is its signer, naming that verifier", () => {
    const next = getSliceWalletOwnerVerifiers(
      sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
    )
    expect(next).toEqual({ ...r1, leanSphincs: next.leanSphincs })
    expect(next.leanSphincs).not.toBe(r1.leanSphincs)
    const moved = encodeSliceWalletOwnerKey({
      leanSphincs,
      passkey,
      verifiers: next
    })
    expect(moved).toBe(getSliceWalletOwnerSigner(moved))
    expect(sliceWalletOwnerKeyPattern.test(moved)).toBe(true)
    expect(readSliceWalletOwnerKey(moved)).toEqual({
      leanSphincs,
      passkey,
      salt: "0x",
      verifiers: next
    })
    expect(getSliceWalletOwnerCompositeKey(moved)).toBe(
      encodeSliceWalletCompositeKey({
        members: [
          concat([r1.passkey, slice(passkey, 1)]),
          concat([next.leanSphincs, leanSphincs])
        ],
        threshold: 2
      })
    )
    expect(getSliceWalletOwnerId(moved)).not.toBe(
      getSliceWalletOwnerId(encodeSliceWalletOwnerKey({ leanSphincs, passkey }))
    )
    // Under the verifiers it names, and no longer under r1's.
    expect(isSliceWalletOwnerKeyUnder(moved, next)).toBe(true)
    expect(isSliceWalletOwnerKeyUnder(moved, r1)).toBe(false)
    expect(
      isSliceWalletOwnerKeyUnder(
        encodeSliceWalletOwnerKey({ leanSphincs, passkey }),
        r1
      )
    ).toBe(true)
  })

  test("has one form: r1's unsalted key is never written as its signer", () => {
    const signer = getSliceWalletOwnerSigner(
      encodeSliceWalletOwnerKey({ leanSphincs, passkey })
    )
    expect(() => readSliceWalletOwnerKey(signer)).toThrow()
    expect(readSliceWalletOwnerSigner(signer)).toBe(
      concat([passkey, leanSphincs])
    )
  })

  test("names only verifiers a released profile has, and a salt of 32 bytes", () => {
    const unknown: Address = "0x000000000000000000000000000000000000dEaD"
    for (const verifiers of [
      { ...r1, composite: unknown },
      { ...r1, leanSphincs: unknown },
      { ...r1, passkey: unknown }
    ])
      expect(() =>
        encodeSliceWalletOwnerKey({ leanSphincs, passkey, salt, verifiers })
      ).toThrow()
    expect(() =>
      encodeSliceWalletOwnerKey({ leanSphincs, passkey, salt: "0x01" })
    ).toThrow()
    const salted = encodeSliceWalletOwnerKey({ leanSphincs, passkey, salt })
    const forged = concat([unknown, slice(salted, 20)])
    expect(() => readSliceWalletOwnerKey(forged)).toThrow()
    expect(() => readSliceWalletOwnerSigner(forged)).toThrow()
    expect(() => readSliceWalletOwnerKey(concat([salted, "0x00"]))).toThrow()
  })
})
