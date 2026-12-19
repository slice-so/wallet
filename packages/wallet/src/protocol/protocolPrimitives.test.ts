import { describe, expect, it } from "bun:test"
import {
  createPublicClient,
  custom,
  hashTypedData,
  keccak256,
  zeroAddress
} from "viem"
import { base } from "viem/chains"
import { predictSliceWalletKernelAccountAddressFromInitConfig } from "./accountPrediction"
import { encodeKernelInstall } from "./kernel/factory"
import { parseSliceWalletUncompressedPublicKey } from "./p256Server"
import { buildSliceWalletPermissionEnableTypedData } from "./permission"
import { createNativeTransferCallRule, getWalletPermissionId } from "./policy"
import {
  buildRecoveryPermissionInitConfig,
  createSliceWalletRecoveryGuardians
} from "./recovery"
import { encodeSliceWalletSessionSigner } from "./sessionKey"
import { deriveTestAccountAddress } from "./test/kernelAddress"
import type {
  SliceKernelInstall,
  SliceWalletFrameSession,
  SliceWalletRegisteredRootCredential,
  WalletGrantKind,
  WalletPolicyDescriptor
} from "./types"

const account = "0x2222222222222222222222222222222222222222"
const recipient = "0x1111111111111111111111111111111111111111"
const signerId = "0x4444444444444444444444444444444444444444"
const recoverySigner = "0x7777777777777777777777777777777777777777"
// Every session key is a leanSPHINCS signer.
const sessionPublicKey = encodeSliceWalletSessionSigner(`0x${"33".repeat(36)}`)
const grantKinds = ["generic", "management", "checkout"] as const

// Kernel v4 install packages are pinned through the digest of each encoded
// install tuple so the fixture stays readable while still covering the full
// policy/signer byte layout.
// These include the source-derived policy/signer CREATE2 deployments.
// Digests and account salts were cross-checked with Kernel's pinned type hashes
// and factory formula, independently of the SDK encoders.
const expectedPermissionVectors = {
  checkout: {
    permissionId: "0xacf0ba22",
    installHashes: [
      "0x14ac59382f7c133878373781e367536dd90b7aadad7efb429976bf471cdb3e67",
      "0xcd6e4188c5ec35569f943924cadf7a2745388f2395213d8071e6162bcb309bcc",
      "0x77b0a59c1db5b3e51309552817380414cc56c0a7c6c54e56d64545104a55a690",
      // CosignedSessionSigner at 0x33aDD4…9F9c40, with the key's ERC-7913
      // signer and its co-signer.
      "0x199c39d6941f8318a59e7d91e5d8d308c49696d1468a9d12cf37ce4f29987904"
    ],
    typedDataHash:
      "0x31bb55d6e78685c830354f2cbd7b9dd4be5d2d3c3d3c2d27953b9ddd17611e30"
  },
  generic: {
    permissionId: "0x8ab806e2",
    // ScopedCallPolicy, TimestampPolicy, RateLimitPolicy, GasPolicy with the
    // account's weekly fee allowance, DenySignaturePolicy, WeightedSigner at
    // 0xD026c0…3e05Fb holding the key's ERC-7913 signer alone (weight 1,
    // threshold 1, no salt), then SpendingLimitHook with the ETH limit.
    installHashes: [
      "0x74dfc6222f799d4bf39e0fad58bfd88c1b57aae60d3ab2be419f51ea1a8787f6",
      "0xe7ac8de0a55d1ea01dcad41078fb89f23bf9c514017dedfc5e9d334a688e3a87",
      "0xfed86e3dd4ffa57655f69dbf0b3d1fe753283112603e808cf8109d9d2931c7ec",
      "0xd7a7343d7ee4c49d7b163540777cb5553b872e30b883034c2e241086163741a1",
      "0x1e59a83cf9a2eb572c8a36d8e628a4068db4065c46a7f66b16ca22a8a0d583e4",
      "0x50368660085d75d4a7712520146d6815614caf507c421ce7a6029fee867340d0",
      "0xd6bca3a3ee1eea1e5c1a102438674a616d37a24cad558f4c978ae111b8c11afb"
    ],
    typedDataHash:
      "0x4c239faaf126a69bffd0a52f7154f7e226f1ebd126133ac8b67d30e59b31356e"
  },
  management: {
    permissionId: "0x42979a97",
    installHashes: [
      "0x8a58734c46e0fc84362a43492cf4e750321b647e161ad144b536ddb9dfb0b608",
      "0x9281e5701224cf497a36cab49c967c40fb2cf542ef3dd7ba8041f3a7d455a390",
      "0x6115366d7102858c9979619c82f35e30109d96292051bea090a45f65cd7efe7e",
      // CosignedSessionSigner with the key and its co-signer, then
      // SlicerRegistryHook v2. No DenySignaturePolicy, as the signer refuses
      // account messages itself.
      "0xf42cfba2f4ec79470805c4d27c8c3d5b28125400026d34d17d53cee3cd509c69",
      "0xd3f52c4add09de0014a93c45eedab7c718056548c16c41f140d3ea5c83b1bf65"
    ],
    typedDataHash:
      "0x0790326c8df53fbe04bd68777828ec7eefca07cf8ccce62e543dd48d7b3afa74"
  }
} as const satisfies Record<
  WalletGrantKind,
  {
    installHashes: readonly `0x${string}`[]
    permissionId: `0x${string}`
    typedDataHash: `0x${string}`
  }
>

const hashInstalls = (installs: readonly SliceKernelInstall[]) =>
  installs.map((install) => keccak256(encodeKernelInstall(install)))

const createSession = (grantKind: WalletGrantKind) => {
  const policy = {
    account,
    // A co-signed key's vectors keep the rule and encoding they were pinned
    // with; an app's grant names its recipient, with its limits beside.
    calls:
      grantKind === "generic"
        ? [createNativeTransferCallRule({ recipient })]
        : [
            {
              parameterRules: [],
              selector: "0x00000000",
              target: recipient,
              valueLimit: 1n
            }
          ],
    chainId: base.id,
    grantKind,
    rateLimit: { count: 1, intervalSec: 60 },
    validAfter: 1_999_996_400,
    validUntil: 2_000_000_000,
    version: 1,
    ...(grantKind === "generic"
      ? {
          feeLimit: { allowance: 10n ** 15n, periodSec: 604_800 },
          spendingLimits: [
            { allowance: 10n ** 16n, periodSec: 86_400, token: zeroAddress }
          ]
        }
      : {})
  } satisfies WalletPolicyDescriptor
  return {
    account,
    chainId: base.id,
    ...(grantKind === "checkout"
      ? { checkout: { allowanceUsdMicros: "25000000" } }
      : {}),
    // Slice co-signs a checkout or store-management key's operations.
    ...(grantKind === "generic" ? {} : { coSignerAddress: recoverySigner }),
    expiresAt: 2_000_000_000,
    grantKind,
    permissionId: "0x00000000",
    policy,
    publicKey: sessionPublicKey,
    signerId
  } satisfies SliceWalletFrameSession
}

const offlineClient = createPublicClient({
  chain: base,
  transport: custom({
    request: async () => {
      throw new Error("Golden vectors must not use RPC.")
    }
  })
})

describe("Kernel v4 protocol primitive vectors", () => {
  it("pins permission ids, install packages, and enable typed-data hashes", async () => {
    for (const grantKind of grantKinds) {
      const session = createSession(grantKind)
      const expected = expectedPermissionVectors[grantKind]
      expect(getWalletPermissionId(session.policy, session.signerId)).toBe(
        expected.permissionId
      )
      // enableNonce pins the install nonce offline instead of reading it from
      // the account, so the vector never touches RPC.
      const typedData = await buildSliceWalletPermissionEnableTypedData({
        address: account,
        client: offlineClient,
        enableNonce: 0n,
        session
      })
      expect(typedData.message.nonce).toBe(0n)
      expect(hashInstalls(typedData.message.packages)).toEqual([
        ...expected.installHashes
      ])
      expect(hashTypedData(typedData)).toBe(expected.typedDataHash)
    }
  })

  it("pins recovery initialization packages and permission id", async () => {
    const recovery = await buildRecoveryPermissionInitConfig({
      recoveryGuardians: createSliceWalletRecoveryGuardians({
        keys: [{ address: recoverySigner, kind: "wallet" }],
        threshold: 1
      })
    })
    expect(recovery.permissionId).toBe("0x84eaac1e")
    expect(hashInstalls(recovery.initConfig)).toEqual([
      "0x5e8b08996f86674800bab1ce51e84032e48fce368f010653e8caa57ee15d5e04",
      "0x7ab9a9779809d529cd825fca9a8cb73d4667e1c1d0d15c1b0026cd0aa0177823",
      "0xeb973ac4cafd7495df55611aff0b20f9deabeb7b9c175f0e353aa78363f00b72"
    ])
  })

  it("pins counterfactual addresses across indexes and init configs", async () => {
    const credential = {
      credentialIdHash: `0x${"66".repeat(32)}`,
      // The owner's key: its passkey's, then its pinned leanSPHINCS key.
      publicKey: `0x04${"55".repeat(64)}d6f4d1dc37be89704002ae78c58c6cb0a65f078c12827cbb7ff50141393401fa27e99805`
    } satisfies SliceWalletRegisteredRootCredential
    const recovery = await buildRecoveryPermissionInitConfig({
      recoveryGuardians: createSliceWalletRecoveryGuardians({
        keys: [{ address: recoverySigner, kind: "wallet" }],
        threshold: 1
      })
    })

    expect(
      predictSliceWalletKernelAccountAddressFromInitConfig({
        chainId: base.id,
        credential
      })
    ).toBe("0x3B1edCac3904aF00bcd93Cb343BaC9Fc01088CC8")
    expect(
      predictSliceWalletKernelAccountAddressFromInitConfig({
        chainId: base.id,
        credential,
        index: 3n
      })
    ).toBe("0x932014802AA6AE31B6bA1659F7E97D6b849e3935")
    expect(
      predictSliceWalletKernelAccountAddressFromInitConfig({
        chainId: base.id,
        credential,
        initConfig: recovery.initConfig
      })
    ).toBe("0x5AD0a9ec3e0443F8D4E90Dd46208b97ceaD87736")
    expect(
      predictSliceWalletKernelAccountAddressFromInitConfig({
        chainId: base.id,
        credential,
        index: 3n,
        initConfig: recovery.initConfig
      })
    ).toBe("0x4fE5811005Be269fCC74F8cdd45F945E780b528C")
    // Each one worked out from the contracts' rules too.
    for (const [index, packages, address] of [
      [0n, [], "0x3B1edCac3904aF00bcd93Cb343BaC9Fc01088CC8"],
      [3n, [], "0x932014802AA6AE31B6bA1659F7E97D6b849e3935"],
      [0n, recovery.initConfig, "0x5AD0a9ec3e0443F8D4E90Dd46208b97ceaD87736"],
      [3n, recovery.initConfig, "0x4fE5811005Be269fCC74F8cdd45F945E780b528C"]
    ] as const)
      expect(
        deriveTestAccountAddress({
          index,
          packages,
          publicKey: credential.publicKey
        })
      ).toBe(address)
  })
})

describe("P-256 public keys", () => {
  it("parses an uncompressed key's coordinates, and nothing else", () => {
    expect(
      parseSliceWalletUncompressedPublicKey(
        `0x04${123n.toString(16).padStart(64, "0")}${456n
          .toString(16)
          .padStart(64, "0")}`
      )
    ).toEqual({ x: 123n, y: 456n })
    for (const publicKey of ["0x04", `0x02${"11".repeat(32)}`] as const)
      expect(() => parseSliceWalletUncompressedPublicKey(publicKey)).toThrow(
        "Expected an uncompressed P-256 public key."
      )
  })
})
