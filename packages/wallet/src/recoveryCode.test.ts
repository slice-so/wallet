import { describe, expect, it } from "bun:test"
import {
  buildRecoveryPermissionInitConfig,
  createSliceWalletRecoveryGuardians,
  createSliceWalletRecoveryKeyGuardians,
  encodeSliceWalletOwnerKey,
  generateSliceWalletLocalOwner,
  getSliceWalletOwnerVerifiers,
  readSliceWalletOwnerKey
} from "./protocol/index"
import {
  encodeSliceWalletRecoveryCode,
  isSliceWalletRecoveryCodeShaped,
  parseSliceWalletRecoveryCode,
  sliceWalletRecoveryCodeUsername
} from "./recoveryCode"
import { createSliceWalletRecoverySeed } from "./recoveryCodeKeys"

const fixedPayload = {
  account: "0x1111111111111111111111111111111111111111",
  accountIndex: 1,
  chainId: 8453,
  credentialIdHash: `0x${"22".repeat(32)}`,
  // An owner's key: a passkey's, then a leanSPHINCS key.
  credentialPublicKey: `0x04${"33".repeat(64)}${"44".repeat(40)}`,
  // r1's leanSPHINCS verifier.
  leanSphincsVerifier: "0x567C52DC64AE0bcd66AEFfE7ADCa6c7224c08999",
  recoveryGuardians: {
    guardians: [
      { address: "0x5555555555555555555555555555555555555555", weight: 1 }
    ],
    threshold: 1
  },
  recoverySeed:
    "0x0000000000000000000000000000000000000000000000000000000000000001"
} as const

// The body as the format lays it out (chain, account, seed, index,
// credential id hash, passkey, the genesis flag 0, the version 5, the seed
// key's verifier, the owner's three verifiers, its leanSPHINCS key, its
// salt's length 0, the guardians: threshold 1, one guardian, its id and
// weight 1, then two zero bytes), its SHA-256 checksum under "SLW", in
// Crockford base32.
const fixedCode =
  "SLW-000221-8H248H-248H24-8H248H-248H24-8H248H-248000-000000-000000-000000-000000-000000-000000-000000-000004-0J48H2-48H248-H248H2-48H248-H248H2-48H248-H248H2-48H248-H248G4-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-R00NB7-RMPWCJ-Q0QKB6-NVZYFB-EADHS2-9G49K7-FYJ3SZ-0C59VM-M9VZDY-99T33D-XNCC9Y-7T883Y-RMTHN9-A0PW0S-R5A96T-320GG3-PPZDB7-RMPWCJ-Q0QKB6-NVZYFB-EADHS2-9G49K5-248H24-8H248H-248H24-8H248H-248H24-8H248H-248H24-8H248H-248H24-8H248H-248G00-000105-ANANAN-ANANAN-ANANAN-ANANAN-ANANAN-AM0000-8003RB-SZXB"
// Version 4's body, the same bytes, which held r1's unsalted owner key
// alone.
const versionFourCode =
  "SLW-000221-8H248H-248H24-8H248H-248H24-8H248H-248000-000000-000000-000000-000000-000000-000000-000000-000004-0J48H2-48H248-H248H2-48H248-H248H2-48H248-H248H2-48H248-H248G4-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-R00H24-8H248H-248H24-8H248H-248H24-8H248H-248H24-8H248H-248H24-800004-0NANAN-ANANAN-ANANAN-ANANAN-ANANAN-ANAG00-0102X0-B0JY"
// Version 3's body, the same bytes, whose seed gave a secp256k1 key beside
// the leanSPHINCS key.
const versionThreeCode =
  "SLW-000221-8H248H-248H24-8H248H-248H24-8H248H-248000-000000-000000-000000-000000-000000-000000-000000-000004-0J48H2-48H248-H248H2-48H248-H248H2-48H248-H248H2-48H248-H248G4-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-R00D24-8H248H-248H24-8H248H-248H24-8H248H-248H24-8H248H-248H24-800004-0NANAN-ANANAN-ANANAN-ANANAN-ANANAN-ANAG00-0103XW-DK13"
// Version 2's body, which carried no guardians: the code was the account's
// only one.
const versionTwoCode =
  "SLW-000221-8H248H-248H24-8H248H-248H24-8H248H-248000-000000-000000-000000-000000-000000-000000-000000-000004-0J48H2-48H248-H248H2-48H248-H248H2-48H248-H248H2-48H248-H248G4-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-R00924-8H248H-248H24-8H248H-248H24-8H248H-248H24-8H248H-248H24-800002-47VDFP"
// Version 1's body, which held a secp256k1 key where the seed is.
const versionOneCode =
  "SLW-000221-8H248H-248H24-8H248H-248H24-8H248H-248000-000000-000000-000000-000000-000000-000000-000000-000004-0J48H2-48H248-H248H2-48H248-H248H2-48H248-H248H2-48H248-H248G4-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-SK6CSK-6CSK6C-R00524-8H248H-248H24-8H248H-248H24-8H248H-248H24-8H248H-248H24-800002-W5RVVY"

describe("Slice wallet recovery codes", () => {
  it("matches the permanent recovery-code vector", () => {
    expect(encodeSliceWalletRecoveryCode(fixedPayload)).toBe(fixedCode)
    expect(parseSliceWalletRecoveryCode(fixedCode)).toEqual(fixedPayload)
    expect(sliceWalletRecoveryCodeUsername(fixedPayload.account)).toBe(
      `slice-recovery-${fixedPayload.account}`
    )
  })

  it("round-trips random seeds", () => {
    for (let index = 0; index < 32; index += 1) {
      const payload = {
        account: "0x2222222222222222222222222222222222222222" as const,
        accountIndex: index,
        chainId: 31337,
        credentialIdHash: fixedPayload.credentialIdHash,
        credentialPublicKey: fixedPayload.credentialPublicKey,
        leanSphincsVerifier: fixedPayload.leanSphincsVerifier,
        recoveryGuardians: fixedPayload.recoveryGuardians,
        recoverySeed: createSliceWalletRecoverySeed()
      }
      expect(
        parseSliceWalletRecoveryCode(encodeSliceWalletRecoveryCode(payload))
      ).toEqual(payload)
    }
  })

  it("keeps compact, self-contained genesis installs for replacement recovery keys", async () => {
    const recovery = await buildRecoveryPermissionInitConfig({
      chainId: fixedPayload.chainId,
      recoveryGuardians: createSliceWalletRecoveryKeyGuardians({
        leanSphincs: `0x${"55".repeat(40)}`
      })
    })
    for (const initConfig of [[], recovery.initConfig]) {
      const payload = { ...fixedPayload, initConfig }
      const code = encodeSliceWalletRecoveryCode(payload)
      expect(parseSliceWalletRecoveryCode(code)).toEqual(payload)
      expect(code.length).toBeLessThan(1_200)
      expect(code).not.toBe(fixedCode)
      expect(() => parseSliceWalletRecoveryCode(`${code}00000000`)).toThrow(
        "checksum"
      )
      // Another last character, whichever the code ends in.
      const last = code.endsWith("Z") ? "Y" : "Z"
      expect(() =>
        parseSliceWalletRecoveryCode(`${code.slice(0, -1)}${last}`)
      ).toThrow("checksum")
    }
  })

  it("bounds encoded genesis data before ABI work and supports the guardian limit", async () => {
    // Sixteen guardians: the most a recovery names, in the code and in its
    // installs.
    const recoveryGuardians = createSliceWalletRecoveryGuardians({
      keys: Array.from({ length: 16 }, (_, index) => ({
        address: `0x${(index + 1).toString(16).padStart(40, "0")}` as const,
        kind: "recovery-code" as const,
        leanSphincs: `0x${(index + 1).toString(16).padStart(80, "0")}` as const
      })),
      threshold: 8
    })
    const recovery = await buildRecoveryPermissionInitConfig({
      chainId: fixedPayload.chainId,
      recoveryGuardians
    })
    const payload = {
      ...fixedPayload,
      initConfig: recovery.initConfig,
      recoveryGuardians
    }
    expect(
      parseSliceWalletRecoveryCode(encodeSliceWalletRecoveryCode(payload))
    ).toEqual(payload)
    const install = {
      internalData: "0x",
      module: fixedPayload.account,
      moduleData: "0x",
      moduleType: 1n
    } as const
    expect(() =>
      encodeSliceWalletRecoveryCode({
        ...fixedPayload,
        initConfig: Array.from({ length: 17 }, () => install)
      })
    ).toThrow("genesis installs are invalid")
    expect(() =>
      encodeSliceWalletRecoveryCode({
        ...fixedPayload,
        initConfig: [{ ...install, moduleType: -1n }]
      })
    ).toThrow("genesis installs are invalid")
    expect(() =>
      encodeSliceWalletRecoveryCode({
        ...fixedPayload,
        initConfig: [{ ...install, moduleData: `0x${"11".repeat(4_097)}` }]
      })
    ).toThrow("genesis installs are invalid")
    expect(() =>
      encodeSliceWalletRecoveryCode({
        ...fixedPayload,
        initConfig: [{ ...install, moduleData: `0x${"11".repeat(4_096)}` }]
      })
    ).toThrow("genesis installs are too large")
  })

  it("uses a single unversioned recovery-code format", () => {
    const code = encodeSliceWalletRecoveryCode(fixedPayload)

    expect(code.startsWith("SLW-")).toBe(true)
    expect(parseSliceWalletRecoveryCode(code)).toEqual(fixedPayload)
  })

  it("normalizes ambiguous body characters after validating the prefix", () => {
    expect(
      parseSliceWalletRecoveryCode(fixedCode.replace("000221", "OOO22L"))
    ).toEqual(fixedPayload)
    expect(() =>
      parseSliceWalletRecoveryCode(fixedCode.replace("SLW", "SIW"))
    ).toThrow("prefix")
  })

  it("accepts lowercase, dash-free, and whitespace-mangled input", () => {
    expect(parseSliceWalletRecoveryCode(fixedCode.toLowerCase())).toEqual(
      fixedPayload
    )
    expect(parseSliceWalletRecoveryCode(fixedCode.replaceAll("-", ""))).toEqual(
      fixedPayload
    )
    expect(
      parseSliceWalletRecoveryCode(fixedCode.replaceAll("-", " \n\t"))
    ).toEqual(fixedPayload)
  })

  it("rejects versioned, malformed, and checksum-invalid codes", () => {
    expect(() =>
      parseSliceWalletRecoveryCode(fixedCode.replace("SLW-", "SLW2-"))
    ).toThrow("length")
    expect(() => parseSliceWalletRecoveryCode(`${fixedCode}0`)).toThrow(
      "length"
    )
    expect(() =>
      parseSliceWalletRecoveryCode(`${fixedCode.replaceAll("-", "")}0`)
    ).toThrow("length")
    expect(() =>
      parseSliceWalletRecoveryCode(`${fixedCode.slice(0, -1)}Z`)
    ).toThrow("checksum")
    expect(isSliceWalletRecoveryCodeShaped(fixedCode)).toBe(true)
    expect(isSliceWalletRecoveryCodeShaped("not-a-code")).toBe(false)
  })

  it("carries an owner's key whole, its verifiers and salt among it", () => {
    const verifiers = getSliceWalletOwnerVerifiers("slice-kernel-v4-ep09-r1")
    for (const salt of ["0x", `0x${"ab".repeat(32)}`] as const) {
      const credentialPublicKey = encodeSliceWalletOwnerKey({
        leanSphincs: `0x${"44".repeat(40)}`,
        passkey: `0x04${"33".repeat(64)}`,
        salt,
        verifiers
      })
      const payload = {
        ...fixedPayload,
        credentialPublicKey,
        leanSphincsVerifier: verifiers.leanSphincs
      }
      const parsed = parseSliceWalletRecoveryCode(
        encodeSliceWalletRecoveryCode(payload)
      )
      expect(parsed).toEqual(payload)
      expect(readSliceWalletOwnerKey(parsed.credentialPublicKey)).toEqual({
        leanSphincs: `0x${"44".repeat(40)}`,
        passkey: `0x04${"33".repeat(64)}`,
        salt,
        verifiers
      })
    }
    // A verifier Slice knows no leanSPHINCS verifier at.
    expect(() =>
      encodeSliceWalletRecoveryCode({
        ...fixedPayload,
        leanSphincsVerifier: "0x5555555555555555555555555555555555555555"
      })
    ).toThrow()
  })

  it("refuses a code of an earlier version", () => {
    for (const code of [
      versionOneCode,
      versionTwoCode,
      versionThreeCode,
      versionFourCode
    ])
      expect(() => parseSliceWalletRecoveryCode(code)).toThrow(
        "earlier version"
      )
  })

  it("carries the account's whole guardian set, the code at its weight", () => {
    const codeKey = {
      address: "0x6666666666666666666666666666666666666666",
      kind: "recovery-code",
      leanSphincs: `0x${"77".repeat(40)}`
    } as const
    const others = [
      {
        kind: "passkey",
        publicKey: `0x04${"88".repeat(64)}${"99".repeat(40)}`
      },
      { address: "0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa", kind: "wallet" },
      { address: "0xbBbBBBBbbBBBbbbBbbBbbbbBBbBbbbbBbBbbBBbB", kind: "wallet" }
    ] as const
    // The code at k, or required (n − k + 1, threshold n + 1), k = 2.
    for (const [weight, threshold] of [
      [2, 2],
      [2, 4]
    ] as const) {
      const recoveryGuardians = createSliceWalletRecoveryGuardians({
        keys: [{ ...codeKey, weight }, ...others],
        threshold
      })
      const payload = { ...fixedPayload, recoveryGuardians }
      const code = encodeSliceWalletRecoveryCode(payload)
      expect(parseSliceWalletRecoveryCode(code)).toEqual(payload)
      // 23 bytes, under 45 characters with their dashes, for each guardian
      // past the first.
      expect(code.length).toBeLessThan(fixedCode.length + 3 * 45)
    }
    expect(() =>
      encodeSliceWalletRecoveryCode({
        ...fixedPayload,
        recoveryGuardians: {
          guardians: fixedPayload.recoveryGuardians.guardians,
          threshold: 2
        }
      })
    ).toThrow("reachable")
  })

  it("rejects an invalid seed and chain bounds before encoding", () => {
    for (const recoverySeed of [`0x${"00".repeat(31)}`, "0x1234", "seed"])
      expect(() =>
        encodeSliceWalletRecoveryCode({
          ...fixedPayload,
          recoverySeed: recoverySeed as `0x${string}`
        })
      ).toThrow("seed")
    expect(() =>
      encodeSliceWalletRecoveryCode({ ...fixedPayload, chainId: 0 })
    ).toThrow("chain id")
    expect(() =>
      encodeSliceWalletRecoveryCode({ ...fixedPayload, chainId: 0x1_0000_0000 })
    ).toThrow("chain id")
  })
})

it("keeps all creation owners in a code for a mixed or local-only account", async () => {
  const local = await generateSliceWalletLocalOwner({
    saveSeed: async () => {}
  })
  const primary = {
    credentialIdHash: fixedPayload.credentialIdHash,
    publicKey: fixedPayload.credentialPublicKey
  }
  const mixed = { ...fixedPayload, creationOwners: [primary, local] }
  const localOnly = {
    ...fixedPayload,
    credentialIdHash: local.credentialIdHash,
    credentialPublicKey: local.publicKey
  }
  for (const payload of [mixed, localOnly]) {
    expect(
      parseSliceWalletRecoveryCode(encodeSliceWalletRecoveryCode(payload))
    ).toEqual(payload)
  }
  expect(() =>
    encodeSliceWalletRecoveryCode({
      ...mixed,
      creationOwners: [primary, primary]
    })
  ).toThrow()
  expect(() =>
    encodeSliceWalletRecoveryCode({ ...mixed, creationOwners: [local] })
  ).toThrow()
  expect(() =>
    encodeSliceWalletRecoveryCode({
      ...localOnly,
      credentialIdHash: primary.credentialIdHash
    })
  ).toThrow()
})
