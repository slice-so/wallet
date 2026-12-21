import { describe, expect, test } from "bun:test"
import {
  authorizationRevocationRegistryAbi,
  weightedValidatorAbi
} from "@slicekit/abi/wallet"
import {
  type Address,
  bytesToHex,
  encodeAbiParameters,
  encodeFunctionData,
  encodePacked,
  type Hex,
  hexToBytes,
  keccak256,
  pad,
  parseAbi,
  zeroAddress,
  zeroHash
} from "viem"
import {
  assertSliceWalletAppAccountCalls,
  getSliceWalletGrantRevocationProofMessage,
  readSliceWalletGrantRevocation
} from "./appAccountCalls"
import {
  createPermit2AllowanceCallRules,
  generateSliceWalletSessionKey,
  signSliceWalletSessionKey,
  sliceWalletAuthorizationContractAddresses,
  sliceWalletKernelAddresses,
  sliceWalletPermit2Address
} from "./protocol/index"
import {
  encodeKernelPermissionUninstallCalls,
  getKernelPermissionInstalls,
  kernelCallPolicyPermissionsAbiParameter,
  kernelValidationManagementAbi
} from "./protocol/kernel"
import { encodeSliceWalletAppGrantSignerData } from "./protocol/permission"
import type { SliceKernelPermissionData } from "./protocol/types/kernel"

type Call = { data: Hex; to: Address; value: bigint }

const account = "0x00000000000000000000000000000000000000aa" as Address
const recipient = "0x00000000000000000000000000000000000000bb" as Address
const chainId = 8453
/** Stands for an operation's call data, which the proofs bind. */
const callDataOf = (calls: readonly Call[]) =>
  bytesToHex(
    new TextEncoder().encode(
      JSON.stringify(calls, (_, v) =>
        typeof v === "bigint" ? v.toString() : v
      )
    )
  )

/**
 * An app grant's session key, as the app's signer frame holds it:
 * leanSPHINCS, WeightedSigner's configuration of it alone on chain, its
 * signer named in its proof.
 */
const sessionKey = async () => {
  const key = await generateSliceWalletSessionKey()
  return {
    configuration: keccak256(
      encodeSliceWalletAppGrantSignerData(key.publicKey)
    ),
    sign: (message: Hex) =>
      signSliceWalletSessionKey({
        message: hexToBytes(message),
        privateKey: key.privateKey,
        signer: key.publicKey
      }),
    signer: key.publicKey
  }
}

/**
 * A checkout or store-management key: leanSPHINCS, its id on chain beside
 * its co-signer, its signer named in its proof.
 */
const cosignedKey = async () => {
  const key = await generateSliceWalletSessionKey()
  return {
    configuration: [key.signerId, recipient, true] as const,
    sign: (message: Hex) =>
      signSliceWalletSessionKey({
        message: hexToBytes(message),
        privateKey: key.privateKey,
        signer: key.publicKey
      }),
    signer: key.publicKey
  }
}

const permission = (
  id: Hex,
  policies: readonly Address[],
  signer: Address = sliceWalletKernelAddresses.weightedSigner,
  hook?: Address
) =>
  ({
    id,
    policies: policies.map((address, index) => ({
      address,
      data: `0x0${index + 1}` as Hex
    })),
    ...(hook === undefined ? {} : { hook: { address: hook, data: "0x5678" } }),
    signer: { address: signer, data: "0x1234" }
  }) as unknown as SliceKernelPermissionData

const grant = permission("0xa1000001", [
  sliceWalletKernelAddresses.scopedCallPolicy,
  sliceWalletKernelAddresses.rateLimitPolicy
])
const checkoutGrant = permission(
  "0xa1000002",
  [sliceWalletKernelAddresses.scopedCallPolicy],
  sliceWalletKernelAddresses.cosignedSessionSigner
)
const recovery = permission(
  "0xc1000001",
  [sliceWalletKernelAddresses.timelockPolicy],
  sliceWalletKernelAddresses.weightedSigner
)

/**
 * A chain holding `installed`, each permission's signer keeping `keys`: an
 * app grant's configuration hash, a co-signed key's configuration.
 */
const chain = (
  installed: readonly SliceKernelPermissionData[],
  keys: Record<string, Hex | readonly [Address, Address, boolean]>,
  encoded: Hex = "0x"
) => {
  const state = { reads: 0 }
  const client = {
    multicall: async ({
      contracts
    }: {
      contracts: readonly {
        address: Address
        args: readonly unknown[]
        functionName: string
      }[]
    }) => {
      state.reads += 1
      return contracts.map(({ address, args, functionName }) => {
        if (functionName === "encodedPermissions") {
          if (encoded !== "0x") {
            const [, approve] = createPermit2AllowanceCallRules({
              token: account,
              spender: recipient,
              validUntil: 2_000_000_000
            })
            if (!approve) throw new Error("Missing Permit2 rule")
            expect(address).toBe(sliceWalletKernelAddresses.scopedCallPolicy)
            expect(args).toEqual([
              pad(grant.id, { dir: "right" }),
              keccak256(
                encodePacked(
                  ["bytes1", "address", "bytes4"],
                  ["0x00", approve.target, approve.selector]
                )
              ),
              account
            ])
          }
          return { status: "success", result: encoded }
        }
        if (functionName === "validationInfo") {
          const id = `0x${(args[0] as Hex).slice(4, 12)}`
          const held = installed.find(
            (candidate) => candidate.id.toLowerCase() === id.toLowerCase()
          )
          return {
            result: {
              installed: held !== undefined,
              nonce: 0,
              policies: held?.policies.map((policy) => policy.address) ?? [],
              scopedExecutionHook:
                held?.hook?.address ??
                "0x0000000000000000000000000000000000000000",
              signer:
                held?.signer.address ??
                "0x0000000000000000000000000000000000000000"
            },
            status: "success"
          }
        }
        const id = (args[0] as Hex).slice(0, 10).toLowerCase()
        const held = installed.find(
          (candidate) =>
            candidate.id.toLowerCase() === id &&
            candidate.signer.address.toLowerCase() === address.toLowerCase()
        )
        const key = keys[id]
        if (held !== undefined && key !== undefined)
          return { result: key, status: "success" }
        return {
          result:
            address.toLowerCase() ===
            sliceWalletKernelAddresses.cosignedSessionSigner.toLowerCase()
              ? [zeroAddress, zeroAddress, false]
              : zeroHash,
          status: "success"
        }
      })
    }
  }
  return { client: client as never, state }
}

/** An operation of `calls`, with each grant's proof from `signers`. */
const operation = async (
  calls: readonly Call[],
  signers: Record<
    string,
    { sign: (message: Hex) => Promise<Hex>; signer: Hex }
  > = {}
) => {
  const callData = callDataOf(calls)
  const proofs = await Promise.all(
    Object.entries(signers).map(async ([permissionId, signer]) => ({
      permissionId: permissionId as Hex,
      signature: await signer.sign(
        getSliceWalletGrantRevocationProofMessage({
          account,
          callData,
          chainId,
          permissionId: permissionId as Hex
        })
      ),
      signer: signer.signer
    }))
  )
  return { callData, calls, proofs }
}

const check = (
  op: Awaited<ReturnType<typeof operation>>,
  setup: ReturnType<typeof chain>
) =>
  assertSliceWalletAppAccountCalls({
    account,
    callData: op.callData,
    calls: op.calls,
    chainId,
    client: setup.client,
    proofs: op.proofs
  })

const refused = (promise: Promise<void>) =>
  expect(promise).rejects.toThrow(
    "Apps can't change your account's settings. Nothing was signed."
  )

const uninstallsOf = (target: SliceKernelPermissionData) =>
  encodeKernelPermissionUninstallCalls(account, target) as readonly Call[]

describe("an app's calls on the account", () => {
  test("calls to anything else are not the rule's, and read nothing", async () => {
    const setup = chain([], {})
    await check(
      await operation([{ data: "0x", to: recipient, value: 1n }]),
      setup
    )
    expect(setup.state.reads).toBe(0)
  })

  test("an app revokes the grants whose keys it holds, in one read", async () => {
    const [appGrant, checkout] = await Promise.all([
      sessionKey(),
      cosignedKey()
    ])
    const setup = chain([grant, checkoutGrant], {
      [checkoutGrant.id]: checkout.configuration,
      [grant.id]: appGrant.configuration
    })
    const calls = [
      { data: "0x" as Hex, to: recipient, value: 0n },
      ...uninstallsOf(grant),
      ...uninstallsOf(checkoutGrant)
    ]
    expect(
      readSliceWalletGrantRevocation({ account, calls })?.map(({ id }) => id)
    ).toEqual([grant.id, checkoutGrant.id])
    await check(
      await operation(calls, {
        [checkoutGrant.id]: checkout,
        [grant.id]: appGrant
      }),
      setup
    )
    expect(setup.state.reads).toBe(1)
  })

  test("a co-signed key's proof names the key its signer holds, signed by that key", async () => {
    const [held, stranger] = await Promise.all([cosignedKey(), cosignedKey()])
    const setup = chain([checkoutGrant], {
      [checkoutGrant.id]: held.configuration
    })
    const calls = uninstallsOf(checkoutGrant)
    const revoke = (signer: {
      sign: (message: Hex) => Promise<Hex>
      signer: Hex
    }) => operation(calls, { [checkoutGrant.id]: signer })
    // Another key, naming itself; the held key's name over another's
    // signature; the held key's signature under another's name.
    await refused(check(await revoke(stranger), setup))
    await refused(
      check(await revoke({ sign: stranger.sign, signer: held.signer }), setup)
    )
    await refused(
      check(await revoke({ sign: held.sign, signer: stranger.signer }), setup)
    )
    await check(await revoke(held), setup)
  })

  test("refuses a grant whose installed call policy was not read", async () => {
    const other = permission(grant.id, [recipient])
    const key = await sessionKey()
    const setup = chain([other], { [other.id]: key.configuration })
    await refused(
      check(await operation(uninstallsOf(other), { [other.id]: key }), setup)
    )
  })

  test("requires a zero-value lockdown for the grant's token and spender after the signer", async () => {
    const key = await sessionKey()
    const keys = { [grant.id]: key.configuration }
    const token = "0x1111111111111111111111111111111111111111"
    const encoded = encodeAbiParameters(
      [
        kernelCallPolicyPermissionsAbiParameter.components[3],
        kernelCallPolicyPermissionsAbiParameter.components[4]
      ],
      [
        0n,
        [token, recipient].map((address, i) => ({
          condition: 0,
          offset: BigInt(i * 32),
          params: [pad(address as Address)]
        }))
      ]
    )
    const setup = chain([grant], keys, encoded)
    const lockdown = (asset: Address, spender: Address) => ({
      data: encodeFunctionData({
        abi: parseAbi([
          "struct Pair { address token; address spender; }",
          "function lockdown(Pair[] approvals)"
        ]),
        args: [[{ token: asset, spender }]],
        functionName: "lockdown"
      }),
      to: sliceWalletPermit2Address,
      value: 0n
    })
    const uninstall = uninstallsOf(grant)
    const clear = lockdown(token, recipient)
    const signed = (calls: readonly Call[]) =>
      operation(calls, { [grant.id]: key })
    for (const calls of [
      uninstall,
      [...uninstall, lockdown(account, recipient)],
      [...uninstall, lockdown(token, account)],
      [clear, ...uninstall],
      [...uninstall, { ...clear, value: 1n }]
    ])
      await refused(check(await signed(calls), setup))
    const valid = await signed([...uninstall, clear])
    await check(valid, setup)
    await refused(check(valid, chain([grant], keys, "0x1234")))
  })

  test("an app revokes a grant with a spending limit: its hook first, then the rest, then Permit2's lockdown", async () => {
    const limited = permission(
      "0xa1000003",
      [sliceWalletKernelAddresses.scopedCallPolicy],
      sliceWalletKernelAddresses.weightedSigner,
      sliceWalletKernelAddresses.spendingLimitHook
    )
    const key = await sessionKey()
    const setup = chain([limited], { [limited.id]: key.configuration })
    // Stands for the lockdown of the allowances its key may have set.
    const lockdown = {
      data: "0xcc53287f" as Hex,
      to: sliceWalletPermit2Address,
      value: 0n
    }
    const calls = [...uninstallsOf(limited), lockdown]
    expect(
      readSliceWalletGrantRevocation({ account, calls })?.map(
        ({ uninstalls }) => uninstalls.map(({ moduleType }) => moduleType)
      )
    ).toEqual([[11n, 5n, 6n]])
    await check(await operation(calls, { [limited.id]: key }), setup)
    // Leaving the hook installed, or uninstalling one the chain doesn't
    // hold, is refused.
    const [, ...withoutHook] = uninstallsOf(limited)
    await refused(
      check(await operation(withoutHook, { [limited.id]: key }), setup)
    )
    const unhooked = chain([{ ...limited, hook: undefined }], {
      [limited.id]: key.configuration
    })
    await refused(
      check(await operation(calls, { [limited.id]: key }), unhooked)
    )
  })

  test("nothing else runs between a grant's first uninstall and its signer's", async () => {
    const key = await sessionKey()
    const setup = chain([grant], { [grant.id]: key.configuration })
    const [firstPolicy, ...rest] = uninstallsOf(grant)
    if (firstPolicy === undefined) throw new Error("Expected the uninstalls.")
    const elsewhere = { data: "0x" as Hex, to: recipient, value: 0n }
    const interleaved = [firstPolicy, elsewhere, ...rest]
    expect(
      readSliceWalletGrantRevocation({ account, calls: interleaved })
    ).toBeNull()
    await refused(
      check(await operation(interleaved, { [grant.id]: key }), setup)
    )
    // Before the first uninstall and after the signer's, as any call.
    expect(
      readSliceWalletGrantRevocation({
        account,
        calls: [elsewhere, ...uninstallsOf(grant), elsewhere]
      })?.map(({ id }) => id)
    ).toEqual([grant.id])
  })

  test("no proof, another key's, or a proof of other calls is refused", async () => {
    const [held, stranger] = await Promise.all([sessionKey(), sessionKey()])
    const setup = chain([grant], { [grant.id]: held.configuration })
    const calls = uninstallsOf(grant)
    await refused(check(await operation(calls), setup))
    await refused(
      check(await operation(calls, { [grant.id]: stranger }), setup)
    )
    const proven = await operation(calls, { [grant.id]: held })
    const other = await operation([
      ...calls,
      { data: "0x", to: recipient, value: 1n }
    ])
    await refused(check({ ...other, proofs: proven.proofs }, setup))
  })

  test("never leave a grant with fewer policies, nor touch another kind of permission", async () => {
    const key = await sessionKey()
    const keys = {
      [grant.id]: key.configuration,
      [recovery.id]: key.configuration
    }
    const setup = chain([grant, recovery], keys)
    const [firstPolicy, , signer] = uninstallsOf(grant)
    if (firstPolicy === undefined || signer === undefined)
      throw new Error("Expected the grant's uninstalls.")
    const signers = { [grant.id]: key }
    await refused(check(await operation([firstPolicy], signers), setup))
    await refused(check(await operation([firstPolicy, signer], signers), setup))
    await refused(
      check(
        await operation(uninstallsOf(recovery), { [recovery.id]: key }),
        setup
      )
    )
    // A grant the chain doesn't hold: an unused grant ends with its key.
    await refused(
      check(await operation(uninstallsOf(grant), signers), chain([], keys))
    )
  })

  test("refuse installs, burns of the shared key, and calls on the root or modules, its owner changes included", async () => {
    const setup = chain([grant], {})
    const calls: readonly Call[] = [
      {
        data: encodeFunctionData({
          abi: kernelValidationManagementAbi,
          args: [getKernelPermissionInstalls(grant)],
          functionName: "installModule"
        } as never),
        to: account,
        value: 0n
      },
      {
        data: encodeFunctionData({
          abi: kernelValidationManagementAbi,
          args: [0n, 5n],
          functionName: "setNonce"
        }),
        to: account,
        value: 0n
      },
      {
        data: "0x8a91b0e3",
        to: sliceWalletKernelAddresses.weightedValidator,
        value: 0n
      },
      // An app never adds an owner of the root, nor removes one.
      {
        data: encodeFunctionData({
          abi: weightedValidatorAbi,
          args: [`0x${"44".repeat(20)}`, 1],
          functionName: "addOwner"
        }),
        to: sliceWalletKernelAddresses.weightedValidator,
        value: 0n
      },
      {
        data: encodeFunctionData({
          abi: weightedValidatorAbi,
          args: [`0x${"44".repeat(20)}`],
          functionName: "removeOwner"
        }),
        to: sliceWalletKernelAddresses.weightedValidator,
        value: 0n
      },
      { data: "0x", to: sliceWalletKernelAddresses.timelockPolicy, value: 0n }
    ]
    for (const call of calls) {
      expect(
        readSliceWalletGrantRevocation({ account, calls: [call] })
      ).toBeNull()
      await refused(check(await operation([call]), setup))
    }
  })

  test("refuse calls on the authorization chain's contracts: signing every app out, or revoking another app's grant", async () => {
    const setup = chain([grant], {})
    const { authorizationRevocationRegistry, delegationVerifier } =
      sliceWalletAuthorizationContractAddresses
    const calls: readonly Call[] = [
      {
        data: encodeFunctionData({
          abi: authorizationRevocationRegistryAbi,
          functionName: "advanceEpoch"
        }),
        to: authorizationRevocationRegistry,
        value: 0n
      },
      {
        data: encodeFunctionData({
          abi: authorizationRevocationRegistryAbi,
          args: [`0x${"12".repeat(32)}`],
          functionName: "revoke"
        }),
        to: authorizationRevocationRegistry,
        value: 0n
      },
      { data: "0x", to: delegationVerifier, value: 0n }
    ]
    for (const call of calls) {
      expect(
        readSliceWalletGrantRevocation({ account, calls: [call] })
      ).toBeNull()
      await refused(check(await operation([call]), setup))
    }
  })
})
