import { describe, expect, it } from "bun:test"
import { getAddress, type Hex, toHex } from "viem"
import { privateKeyToAccount } from "viem/accounts"
import {
  createSliceWalletRecoveryGuardians,
  getSliceWalletOwnerId,
  getSliceWalletRecoveryGuardianId,
  sliceWalletRecoveryApprovalLimit,
  splitSliceWalletWeightedApprovals
} from "./protocol/index"
import { getTestLeanSphincsSigner } from "./protocol/test/testOwnerKey"
import { encodeSliceWalletSecp256k1Approval } from "./protocol/weightedApproval"
import { getSliceWalletRecoveryNonceKey } from "./recovery"
import {
  signSliceWalletRecoveryApproval,
  signSliceWalletRecoveryPasskeyApproval
} from "./recoveryApprovals"
import { createSliceWalletRecoveryCodeSigner } from "./recoveryCodeKeys"
import {
  createSliceWalletRecoveryApprove,
  openSliceWalletRecoveryCollection
} from "./recoveryCollection"
import { getSliceWalletRecoveryRequestOperations } from "./recoveryRequest"
import { createTestOwner, testOwnerSigner } from "./test/testOwner"
import type { SliceWalletRecoveryRequest } from "./types/recoveryRequest"

const alice = privateKeyToAccount(toHex(0xa11cen, { size: 32 }))
const bob = privateKeyToAccount(toHex(0xb0bn, { size: 32 }))
const carol = privateKeyToAccount(toHex(0xc0cn, { size: 32 }))
const permissionId = "0x5ec0e7ed" as const
const threeOfThree = {
  guardians: [alice, bob, carol].map(({ address }) => ({ address, weight: 1 })),
  threshold: 3
}
const request: SliceWalletRecoveryRequest = {
  account: getAddress("0x000000000000000000000000000000000000acc0"),
  accountIndex: 0,
  chainIds: [1, 8453],
  configuration: `0x${"c0".repeat(32)}`,
  factoryVersion: "slice-kernel-v4-ep09-r1",
  finalizer: alice.address,
  nonce:
    getSliceWalletRecoveryNonceKey({ permissionId, requestKey: 0x51c3n }) <<
    64n,
  permissionId,
  replacement: {
    credentialIdHash: `0x${"11".repeat(32)}`,
    // An owner's key: a passkey's, then a leanSPHINCS key.
    publicKey: `0x04${"22".repeat(64)}${"33".repeat(40)}`,
    salt: `0x${"5a".repeat(32)}`
  }
}
const approve = (signer: typeof bob) =>
  signSliceWalletRecoveryApproval({
    guardian: signer.address,
    request,
    signTypedData: (typedData) => signer.signTypedData(typedData)
  })

const memoryStorage = () => {
  const values = new Map<string, string>()
  return {
    getItem: (key: string) => values.get(key) ?? null,
    removeItem: (key: string) => values.delete(key),
    setItem: (key: string, value: string) => values.set(key, value),
    values
  }
}

describe("collecting approvals", () => {
  it("keeps extra replies after reload but fits the heaviest replies and requester in both operations", async () => {
    const storage = memoryStorage()
    const others = Array.from({ length: 10 }, (_, index) =>
      privateKeyToAccount(toHex(index + 1, { size: 32 }))
    )
    // The last reply has weight three. It and seven others must fit beside Alice.
    const recoveryGuardians = {
      guardians: [alice, ...others].map(({ address }, index) => ({
        address,
        weight: index === others.length ? 3 : 1
      })),
      threshold: 11
    }
    const open = () =>
      openSliceWalletRecoveryCollection({ recoveryGuardians, request, storage })
    const collection = await open()
    for (const other of others) await collection.add(await approve(other))
    const selected = collection.approvals().filter((_, i) => i < 7 || i === 9)
    const ordered = selected.sort((a, b) =>
      a.guardian.toLowerCase().localeCompare(b.guardian.toLowerCase())
    )
    const operations = getSliceWalletRecoveryRequestOperations(request)
    const submit = createSliceWalletRecoveryApprove({
      collect: async ({ collection }) => {
        expect(collection.approvals()).toHaveLength(10)
      },
      link: () => "https://id.slice.so/recover",
      storage: () => storage
    })
    const finalizations: Hex[] = []
    const signatures = await submit({
      finalize: async (typedData) => {
        const approval = encodeSliceWalletSecp256k1Approval(
          await alice.signTypedData(typedData)
        )
        finalizations.push(approval)
        return approval
      },
      operations,
      proposal: operations.proposal,
      request: { ...request, recoveryGuardians }
    })
    for (const operation of ["creation", "execution"] as const) {
      const packed = splitSliceWalletWeightedApprovals(
        signatures[operation] ?? "0x"
      )
      expect(packed).toHaveLength(sliceWalletRecoveryApprovalLimit)
      expect(packed).toEqual([
        ...ordered.map((entry) => entry[operation]),
        finalizations[operation === "creation" ? 0 : 1] ?? "0x"
      ])
    }
    expect((await open()).approvals()).toEqual(collection.approvals())
    await expect(
      submit({
        finalize: async () => {
          throw new Error("Should not prompt for an oversized recovery")
        },
        operations,
        proposal: operations.proposal,
        request: {
          ...request,
          recoveryGuardians: { ...recoveryGuardians, threshold: 12 }
        }
      })
    ).rejects.toThrow("more weight")
  })

  it("keeps each guardian's code across reloads, once", async () => {
    const storage = memoryStorage()
    const open = () =>
      openSliceWalletRecoveryCollection({
        recoveryGuardians: threeOfThree,
        request,
        storage: storage
      })
    const collection = await open()
    expect(collection.tally()).toMatchObject({ complete: false, missing: 2 })
    const bobs = await approve(bob)
    await collection.add(bobs)
    await expect(collection.add(bobs)).rejects.toThrow("already here")
    // A reload: the code is still there, checked again.
    const reloaded = await open()
    expect(reloaded.approvals().map(({ guardian }) => guardian)).toEqual([
      bob.address
    ])
    await reloaded.add(await approve(carol))
    expect(reloaded.tally()).toMatchObject({ complete: true, missing: 0 })
    reloaded.remove(carol.address)
    expect((await open()).tally().missing).toBe(1)
    reloaded.clear()
    expect(storage.values.size).toBe(0)
  })

  it("drops a saved code that no longer checks out", async () => {
    const storage = memoryStorage()
    const first = await openSliceWalletRecoveryCollection({
      recoveryGuardians: threeOfThree,
      request,
      storage: storage
    })
    await first.add(await approve(bob))
    // Bob is no longer a guardian: his code is dropped when read.
    const later = await openSliceWalletRecoveryCollection({
      recoveryGuardians: {
        guardians: [alice, carol].map(({ address }) => ({
          address,
          weight: 1
        })),
        threshold: 2
      },
      request,
      storage: storage
    })
    expect(later.approvals()).toEqual([])
  })

  it("collects a passkey guardian's code for a recovery code that asks, at Slice ID's origin", async () => {
    const idOrigin = "https://id.slice.so"
    const code = await createSliceWalletRecoveryCodeSigner({
      leanSphincs: getTestLeanSphincsSigner(),
      recoverySeed: toHex(1, { size: 32 })
    })
    const codeKey = {
      kind: "recovery-code",
      leanSphincs: code.leanSphincsKey
    } as const
    const passkey = await createTestOwner("collected passkey")
    // The code at 2 of 3: one other guardian, the code and the passkey.
    const recoveryGuardians = createSliceWalletRecoveryGuardians({
      keys: [
        { ...codeKey, weight: 2 },
        { kind: "passkey", publicKey: passkey.publicKey },
        { address: bob.address, kind: "wallet" }
      ],
      threshold: 3
    })
    const asked = {
      ...request,
      finalizer: getSliceWalletRecoveryGuardianId(codeKey)
    }
    const signed = await signSliceWalletRecoveryPasskeyApproval({
      idOrigin,
      publicKey: passkey.publicKey,
      request: asked,
      sign: testOwnerSigner(passkey, idOrigin)
    })
    const storage = memoryStorage()
    const collection = await openSliceWalletRecoveryCollection({
      idOrigin,
      recoveryGuardians,
      request: asked,
      storage
    })
    expect(collection.tally()).toMatchObject({ complete: false, missing: 1 })
    expect((await collection.add(signed)).guardian).toBe(
      getSliceWalletOwnerId(passkey.publicKey)
    )
    expect(collection.tally()).toMatchObject({ complete: true, weight: 3 })
    // Read where passkeys can't be checked, the kept code counts for nothing.
    const elsewhere = await openSliceWalletRecoveryCollection({
      recoveryGuardians,
      request: asked,
      storage
    })
    expect(elsewhere.approvals()).toEqual([])
  })
})
