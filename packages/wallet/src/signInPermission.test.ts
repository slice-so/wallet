import { describe, expect, test } from "bun:test"
import { erc6492BootstrapFactoryAbi } from "@slicekit/abi/wallet"
import {
  concat,
  decodeAbiParameters,
  decodeFunctionData,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex,
  hashTypedData,
  keccak256,
  numberToHex,
  pad,
  parseErc6492Signature,
  serializeErc6492Signature,
  size,
  slice,
  stringToHex,
  toHex,
  zeroHash
} from "viem"
import { anvil } from "viem/chains"
import {
  getSliceWalletSignInPermissionNonceKey,
  readSliceWalletInstallNonceKey
} from "./protocol/accountTargetMarkers"
import { sliceWalletKernelAddresses } from "./protocol/constants"
import {
  kernelApprovedInstallAbi,
  kernelFactoryAbi,
  kernelValidationManagementAbi
} from "./protocol/kernel/abi"
import { kernelModuleType } from "./protocol/kernel/constants"
import { resolveSliceWalletDeploymentProfile } from "./protocol/kernel/deploymentProfiles"
import {
  getKernelTypedDataSignHash,
  readKernelTypedDataSignTail
} from "./protocol/kernel/typedDataSign"
import {
  generateSliceWalletSessionKey,
  verifySliceWalletSessionSignature
} from "./protocol/sessionKey"
import { testOwnerKey } from "./protocol/test/testOwnerKey"
import type { SliceKernelClient } from "./protocol/types/kernel"
import { readSliceWalletKeyApproval } from "./protocol/weightedApproval"
import { getSliceWalletAccountCreation } from "./rotation/creation"
import { createSliceWalletServiceAccount } from "./serviceAccount"
import {
  buildSliceWalletSignInPermissionInstallTypedData,
  buildSliceWalletSignInPermissionRevocationCalls,
  createSliceWalletSignInPermissionSigner,
  getSliceWalletSignInPermission,
  getSliceWalletSignInPermissionPreparation,
  parseSliceWalletSignInPermissionSignature
} from "./signInPermission"

const chainId = anvil.id
const { addresses } = resolveSliceWalletDeploymentProfile()
const hashText = (value: string) => keccak256(stringToHex(value))
const validUntil = 1_800_000_000 + 30 * 86_400
const limits = {
  maxRemainingDelegations: 0,
  maxRequestValiditySeconds: 60,
  maxSessionSeconds: 7 * 86_400
}
const audienceScopes = [
  { audience: "https://api.app.example", scopes: ["base", "orders:write"] }
]

/** A Slice ID account created from a passkey with coordinates 3 and 4. */
const passkey = `0x04${"00".repeat(31)}03${"00".repeat(31)}04` as const
const creation = getSliceWalletAccountCreation({
  chainId,
  credential: {
    credentialIdHash: `0x${"aa".repeat(32)}`,
    publicKey: testOwnerKey(passkey)
  },
  index: 0n
})
const account = creation.account

/**
 * The root's approval of an install, as Kernel's `installModule` takes it:
 * one packed passkey approval, signed by no one (the chain checks it).
 */
const approval = (() => {
  const signature = concat([
    toHex(9n, { size: 32 }),
    toHex(10n, { size: 32 }),
    numberToHex(37, { size: 2 }),
    `0x${"cc".repeat(37)}`,
    stringToHex(',"origin":"https://id.slice.so","crossOrigin":false}')
  ])
  return concat([
    "0x01",
    numberToHex(84, { size: 2 }),
    sliceWalletKernelAddresses.p256KeyVerifier.toLowerCase() as Hex,
    slice(passkey, 1, 65),
    numberToHex(size(signature), { size: 2 }),
    signature
  ])
})()

const delegationTypes = {
  AudienceScope: [
    { name: "audience", type: "string" },
    { name: "scopes", type: "string[]" }
  ],
  Delegation: [
    { name: "issuer", type: "string" },
    { name: "delegate", type: "string" },
    { name: "audienceScopes", type: "AudienceScope[]" },
    { name: "id", type: "bytes32" },
    { name: "epoch", type: "uint64" },
    { name: "validAfter", type: "uint64" },
    { name: "validUntil", type: "uint64" },
    { name: "maxRequestValiditySeconds", type: "uint32" },
    { name: "remainingDelegations", type: "uint32" },
    { name: "delegateProfile", type: "string" },
    { name: "requiredComponents", type: "string[]" },
    { name: "parentGrantHash", type: "bytes32" }
  ]
} as const

/** An ERC-8395 grant the app's key signs as the account. */
const grant = {
  domain: {
    chainId,
    name: "ERC-8128 Delegation",
    verifyingContract: "0xb834E10D8CD7B7dC0b1CA71fe8522262591eEFB0",
    version: "1"
  },
  message: {
    audienceScopes: [
      { audience: "https://api.app.example", scopes: ["orders:write"] }
    ],
    delegate:
      "urn:ietf:params:oauth:jwk-thumbprint:sha-256:0000000000000000000000000000000000000000000",
    delegateProfile: "ML-DSA-44",
    epoch: 0n,
    id: keccak256("0x01"),
    issuer: `eip155:${chainId}:${account}`,
    maxRequestValiditySeconds: 60,
    parentGrantHash: zeroHash,
    remainingDelegations: 0,
    requiredComponents: ["@method", "@authority"],
    validAfter: 1_800_000_000n,
    validUntil: 1_800_000_000n + 7n * 86_400n
  },
  primaryType: "Delegation",
  types: delegationTypes
} as const

const policyParameters = [
  { name: "validUntil", type: "uint48" },
  {
    components: [
      { name: "anyAudience", type: "bool" },
      { name: "audiences", type: "bytes32[]" },
      { name: "anyScope", type: "bool" },
      { name: "scopes", type: "bytes32[]" },
      { name: "maxSessionSeconds", type: "uint64" },
      { name: "maxRequestValiditySeconds", type: "uint32" },
      { name: "maxRemainingDelegations", type: "uint32" }
    ],
    name: "limits",
    type: "tuple"
  }
] as const

const signerFor = async () => {
  const key = await generateSliceWalletSessionKey()
  const permission = getSliceWalletSignInPermission({
    audienceScopes,
    limits,
    signer: key.publicKey,
    validUntil
  })
  const preparation = getSliceWalletSignInPermissionPreparation({
    approval,
    chainId,
    creation,
    permission
  })
  return {
    key,
    preparation,
    signer: createSliceWalletSignInPermissionSigner({
      account,
      audienceScopes,
      chainId,
      limits,
      preparation,
      privateKey: key.privateKey,
      validUntil
    })
  }
}

describe("an app's sign-in permission", () => {
  test("is GrantSignaturePolicy with its lists, limits and expiry, then WeightedSigner with the key, at its own install nonce", async () => {
    const key = await generateSliceWalletSessionKey()
    const permission = getSliceWalletSignInPermission({
      audienceScopes,
      limits,
      signer: key.publicKey,
      validUntil
    })
    const [policy, signer] = permission.installs
    if (policy === undefined || signer === undefined)
      throw new Error("Two packages.")
    expect(permission.installs).toHaveLength(2)
    expect(policy.moduleType).toBe(kernelModuleType.policy)
    expect(policy.module).toBe(addresses.grantSignaturePolicy)
    expect(signer.moduleType).toBe(kernelModuleType.signer)
    expect(signer.module).toBe(addresses.weightedSigner)
    const policyData = slice(policy.moduleData, 32)
    expect(slice(policy.moduleData, 0, 32)).toBe(
      pad(permission.id, { dir: "right", size: 32 })
    )
    expect(decodeAbiParameters(policyParameters, policyData)).toEqual([
      validUntil,
      {
        anyAudience: false,
        anyScope: false,
        audiences: [hashText("https://api.app.example")],
        maxRemainingDelegations: 0,
        maxRequestValiditySeconds: 60,
        maxSessionSeconds: 7n * 86_400n,
        scopes: [hashText("base"), hashText("orders:write")].sort()
      }
    ])
    const signerData = slice(signer.moduleData, 32)
    expect(permission.id).toBe(
      slice(keccak256(concat([policyData, signerData])), 0, 4)
    )
    expect(permission.configurationHash).toBe(keccak256(signerData))
    // `0x05`, 19 zero bytes and the id, at sequence 0.
    expect(permission.installNonce).toBe(
      BigInt(concat(["0x05", pad("0x", { size: 19 }), permission.id])) << 64n
    )
    // Another expiry is another permission.
    expect(
      getSliceWalletSignInPermission({
        audienceScopes,
        limits,
        signer: key.publicKey,
        validUntil: validUntil + 1
      }).id
    ).not.toBe(permission.id)

    const typedData = buildSliceWalletSignInPermissionInstallTypedData({
      account,
      chainId,
      permission
    })
    expect(typedData.primaryType).toBe("InstallPackages")
    expect(typedData.domain).toMatchObject({
      chainId,
      verifyingContract: account
    })
    expect(typedData.message).toEqual({
      nonce: permission.installNonce,
      packages: permission.installs
    })
  })

  test("its preparation creates the account, then hands Kernel the root's approval of its install", async () => {
    const { key, preparation, signer } = await signerFor()
    expect(preparation.address).toBe(
      sliceWalletKernelAddresses.erc6492BootstrapFactory
    )
    const { args, functionName } = decodeFunctionData({
      abi: erc6492BootstrapFactoryAbi,
      data: preparation.data
    })
    expect(functionName).toBe("deployAndCall")
    const [packages, index, call] = args as readonly [unknown, bigint, Hex]
    const deploy = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: creation.factoryData
    })
    expect([packages, index]).toEqual([...deploy.args])
    expect(
      decodeFunctionData({ abi: kernelApprovedInstallAbi, data: call }).args
    ).toEqual([
      false,
      signer.permission.installNonce,
      signer.permission.installs,
      approval
    ])
    expect(signer.signer).toBe(key.publicKey)
  })

  test("signs a grant as the account through the permission: in the preparation's wrapper until installed, bare after", async () => {
    const { key, preparation, signer } = await signerFor()
    const wrapped = await signer.signTypedData(grant)
    const bare = await signer.signTypedData(grant, { installed: true })
    expect(parseErc6492Signature(wrapped)).toEqual({
      address: preparation.address,
      data: preparation.data,
      signature: bare
    })

    // A permission's type and id, the policy's slot and the key's approval,
    // then the tail.
    const read = readKernelTypedDataSignTail(bare)
    if (read === null) throw new Error("No TypedDataSign tail.")
    expect(slice(read.signature, 0, 5)).toBe(
      concat(["0x02", signer.permission.id])
    )
    const [[slot, keyApproval]] = decodeAbiParameters(
      [{ type: "bytes[]" }],
      slice(read.signature, 5)
    )
    if (slot === undefined || keyApproval === undefined)
      throw new Error("Two signatures.")
    expect(
      decodeAbiParameters(
        [
          { type: "bytes32" },
          { type: "bool" },
          { type: "bytes32[11]" },
          { type: "bytes32[]" }
        ],
        slot
      )[3]
    ).toEqual([
      hashText("https://api.app.example"),
      pad("0x01"),
      hashText("orders:write")
    ])
    const { signature, signer: named } = readSliceWalletKeyApproval(keyApproval)
    expect(named).toBe(key.publicKey)
    const approvalHash = hashTypedData({
      domain: {
        name: "WeightedSigner",
        verifyingContract: addresses.weightedSigner,
        version: "0.0.1"
      },
      message: {
        configurationHash: signer.permission.configurationHash,
        hash: getKernelTypedDataSignHash({ account, chainId, ...read }),
        id: pad(signer.permission.id, { dir: "right", size: 32 })
      },
      primaryType: "WeightedMessage",
      types: {
        WeightedMessage: [
          { name: "id", type: "bytes32" },
          { name: "hash", type: "bytes32" },
          { name: "configurationHash", type: "bytes32" }
        ]
      }
    })
    expect(
      verifySliceWalletSessionSignature({
        hash: approvalHash,
        signature,
        signer: key.publicKey
      })
    ).toBe(true)
  })

  test("signs only ERC-8395 grants", async () => {
    const { signer } = await signerFor()
    await expect(
      signer.signTypedData({
        domain: grant.domain,
        message: { contents: "hello" },
        primaryType: "Mail",
        types: { Mail: [{ name: "contents", type: "string" }] }
      })
    ).rejects.toThrow("only ERC-8395 grants")
  })
})

describe("revoking a sign-in permission", () => {
  /** The account's state: its code, the key's nonce and the modules. */
  const accountState = ({
    code = "0x01",
    nonce,
    installed
  }: {
    code?: Hex
    nonce: bigint
    installed: boolean
  }) => {
    const asked: unknown[][] = []
    const client = {
      getCode: async () => code,
      multicall: async ({
        contracts
      }: {
        contracts: readonly { args: unknown[] }[]
      }) => {
        asked.push(contracts.map(({ args }) => args))
        return [nonce, ...contracts.slice(1).map(() => installed)]
      }
    } as unknown as SliceKernelClient
    return { asked, client }
  }
  const sequenceOf = (permission: { installNonce: bigint }) =>
    permission.installNonce >> 64n

  test("burns its install nonce key while it isn't installed, voiding the root's approval", async () => {
    const { signer } = await signerFor()
    const { permission } = signer
    const key = sequenceOf(permission)
    const { asked, client } = accountState({
      installed: false,
      nonce: permission.installNonce
    })
    const calls = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client,
      permission
    })
    // One read of the key's nonce and the permission's modules.
    expect(asked).toHaveLength(1)
    expect(asked[0]?.[0]).toEqual([key])
    expect(calls).toEqual([
      {
        data: encodeFunctionData({
          abi: kernelValidationManagementAbi,
          args: [key, 1n],
          functionName: "setNonce"
        }),
        to: account,
        value: 0n
      }
    ])
    // Past a sequence already burned, the next one.
    const burned = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client: accountState({
        installed: false,
        nonce: permission.installNonce + 4n
      }).client,
      permission
    })
    expect(
      decodeFunctionData({
        abi: kernelValidationManagementAbi,
        data: burned[0]?.data ?? "0x"
      }).args
    ).toEqual([key, 5n])
    // An account without code takes the first one in its deployment.
    const undeployed = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client: accountState({
        code: "0x",
        installed: false,
        nonce: 0n
      }).client,
      permission
    })
    expect(undeployed).toEqual(calls)
  })

  test("uninstalls it once installed: its policy, then its signer", async () => {
    const { signer } = await signerFor()
    const calls = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client: accountState({
        installed: true,
        nonce: signer.permission.installNonce + 1n
      }).client,
      permission: signer.permission
    })
    const [policy, signerInstall] = signer.permission.installs
    expect(
      calls.map(({ data }) =>
        decodeFunctionData({ abi: kernelValidationManagementAbi, data })
      )
    ).toEqual(
      [policy, signerInstall].map((install) => ({
        args: [
          install?.moduleType,
          install?.module,
          encodeAbiParameters(
            [{ type: "bytes" }, { type: "bytes" }],
            [install?.moduleData ?? "0x", install?.internalData ?? "0x"]
          )
        ],
        functionName: "uninstallModule"
      }))
    )
    expect(calls.every(({ to, value }) => to === account && value === 0n)).toBe(
      true
    )
  })

  test("is what Slice's sponsorship admits as the account's own administration", async () => {
    const { signer } = await signerFor()
    const [burn] = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client: accountState({
        installed: false,
        nonce: signer.permission.installNonce
      }).client,
      permission: signer.permission
    })
    expect(burn).toBeDefined()
    expect(
      readSliceWalletInstallNonceKey(
        getSliceWalletSignInPermissionNonceKey(signer.permission.id)
      )
    ).toEqual({ kind: "signInPermission" })
  })
})

describe("a sign-in permission's signature, read alone", () => {
  test("names the permission, its key and, before its install, the root's approval and its passkeys", async () => {
    const { key, signer } = await signerFor()
    const wrapped = await signer.signTypedData(grant)
    const bare = await signer.signTypedData(grant, { installed: true })
    const deploy = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: creation.factoryData
    })
    expect(
      parseSliceWalletSignInPermissionSignature({ account, signature: wrapped })
    ).toEqual({
      install: {
        approval,
        creation: { index: deploy.args[1], packages: deploy.args[0] },
        passkeys: [passkey]
      },
      permissionId: signer.permission.id,
      signature: bare,
      signer: key.publicKey
    })
    expect(
      parseSliceWalletSignInPermissionSignature({ account, signature: bare })
    ).toEqual({
      install: null,
      permissionId: signer.permission.id,
      signature: bare,
      signer: key.publicKey
    })
  })

  test("is nothing for a preparation that is not exactly its install", async () => {
    const { preparation, signer } = await signerFor()
    const bare = await signer.signTypedData(grant, { installed: true })
    const [packages, index, call] = decodeFunctionData({
      abi: erc6492BootstrapFactoryAbi,
      data: preparation.data
    }).args as readonly [
      Parameters<typeof encodeFunctionData>[0]["args"],
      bigint,
      Hex
    ]
    const [, nonce, installs] = decodeFunctionData({
      abi: kernelApprovedInstallAbi,
      data: call
    }).args
    const withCall = (data: Hex) =>
      serializeErc6492Signature({
        address: preparation.address,
        data: encodeFunctionData({
          abi: erc6492BootstrapFactoryAbi,
          args: [packages as never, index, data],
          functionName: "deployAndCall"
        }),
        signature: bare
      })
    const install = (
      replayable: boolean,
      at: bigint,
      packagesInstalled: typeof installs
    ) =>
      encodeFunctionData({
        abi: kernelApprovedInstallAbi,
        args: [replayable, at, packagesInstalled, approval],
        functionName: "installModule"
      })
    const other = await signerFor()
    for (const signature of [
      // Replayable, at another key's nonce, or another key's permission.
      withCall(install(true, nonce, installs)),
      withCall(install(false, 0n, installs)),
      withCall(install(false, nonce, other.signer.permission.installs)),
      // Another account's creation, or another target.
      serializeErc6492Signature({
        address: preparation.address,
        data: encodeFunctionData({
          abi: erc6492BootstrapFactoryAbi,
          args: [packages as never, index + 1n, call],
          functionName: "deployAndCall"
        }),
        signature: bare
      }),
      serializeErc6492Signature({
        address: addresses.factory,
        data: preparation.data,
        signature: bare
      }),
      // Another key's wrapper around this key's signature.
      serializeErc6492Signature({ ...other.preparation, signature: bare })
    ])
      expect(
        parseSliceWalletSignInPermissionSignature({ account, signature })
      ).toBeNull()
  })

  test("is nothing for a root's grant signature or bytes that aren't one", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      account,
      audienceScopes,
      chainId,
      limits,
      privateKey: key.privateKey
    })
    for (const signature of [
      await service.signTypedData(grant, { deployed: true }),
      "0x02",
      "0x1234",
      encodeAbiParameters([{ type: "bytes" }], ["0x02"]),
      42
    ])
      expect(
        parseSliceWalletSignInPermissionSignature({ account, signature })
      ).toBeNull()
  })
})
