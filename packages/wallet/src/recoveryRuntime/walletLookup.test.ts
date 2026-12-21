import { describe, expect, it } from "bun:test"
import { readdirSync, readFileSync } from "node:fs"
import { type Hex, recoverMessageAddress } from "viem"
import { privateKeyToAccount } from "viem/accounts"
import { base } from "viem/chains"
import { parseSiweMessage } from "viem/siwe"
import { predictSliceWalletKernelAccountAddressFromInitConfig } from "../protocol/accountPrediction"
import { sliceWalletKernelV4Ep09R1DeploymentProfileId } from "../protocol/kernel"
import {
  buildRecoveryPermissionInitConfig,
  normalizeSliceWalletRecoveryGuardians
} from "../protocol/recovery"
import { testOwnerKey } from "../protocol/test/testOwnerKey"
import {
  formatSliceWalletRecoveryWalletLookup,
  lookupSliceWalletRecoveryWalletAccounts
} from "./walletLookup"

const issuedAt = "2026-12-01T10:00:00.000Z"
const wallet = privateKeyToAccount(`0x${"77".repeat(32)}`)
const friend = privateKeyToAccount(`0x${"78".repeat(32)}`)
// The wallet is one guardian of two needed.
const recoveryGuardians = normalizeSliceWalletRecoveryGuardians({
  guardians: [
    { address: wallet.address, weight: 1 },
    { address: friend.address, weight: 1 }
  ],
  threshold: 2
})
const credential = {
  credentialIdHash: `0x${"44".repeat(32)}` as const,
  // The owner's key: a passkey's, then a leanSPHINCS key.
  publicKey: testOwnerKey(`0x04${"55".repeat(64)}`)
}

describe("recovery wallet registry lookup", () => {
  it("is the only part of the recovery runtime that names a Slice service", () => {
    // A recovery reads and sends through its chains alone. This lookup only
    // fills an address in, and nothing reads the registry's kept changes
    // for a guardian.
    const directory = new URL(".", import.meta.url)
    expect(
      readdirSync(directory).filter(
        (file) =>
          file.endsWith(".ts") &&
          !file.endsWith(".test.ts") &&
          /service-origins|\/v1\/registry\//.test(
            readFileSync(new URL(file, directory), "utf8")
          )
      )
    ).toEqual(["walletLookup.ts"])
  })

  it("binds the guardian and challenge to the Slice ID sign-in origin", () => {
    const challenge = `0x${"0c".repeat(32)}` as const
    const input = {
      chainId: base.id,
      challenge,
      guardianAddress: wallet.address,
      issuedAt: new Date(issuedAt)
    }
    expect(
      parseSiweMessage(
        formatSliceWalletRecoveryWalletLookup({
          ...input,
          origin: "https://id.slice.so"
        })
      )
    ).toMatchObject({
      address: wallet.address,
      chainId: base.id,
      domain: "id.slice.so",
      issuedAt: input.issuedAt,
      nonce: challenge,
      uri: "https://id.slice.so",
      version: "1"
    })
    expect(
      parseSiweMessage(
        formatSliceWalletRecoveryWalletLookup({
          ...input,
          origin: "http://localhost:3000"
        })
      )
    ).toMatchObject({
      domain: "localhost:3000",
      scheme: "http",
      uri: "http://localhost:3000"
    })
  })

  it("signs a fresh challenge and keeps only accounts its guardians derive", async () => {
    const { initConfig } = await buildRecoveryPermissionInitConfig({
      chainId: base.id,
      recoveryGuardians
    })
    // Never deployed: only its creation gives its address.
    const account = predictSliceWalletKernelAccountAddressFromInitConfig({
      chainId: base.id,
      credential,
      index: 1n,
      initConfig
    })
    const challenge = `0x${"0c".repeat(32)}` as const
    const requests: { body: Record<string, unknown>; path: string }[] = []
    const fetchImpl = (async (input: URL | RequestInfo, init?: RequestInit) => {
      const url = new URL(String(input))
      expect(url.origin).toBe("https://id.slice.so")
      const path = url.pathname
      const body = JSON.parse(String(init?.body)) as Record<string, unknown>
      requests.push({ body, path })
      if (path.endsWith("/challenges"))
        return Response.json({ challenge, issuedAt })
      return Response.json({
        accounts: [
          {
            accountAddress: account,
            accountIndex: 1,
            credentialIdHash: credential.credentialIdHash,
            factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId,
            publicKey: credential.publicKey,
            recoveryGuardians
          },
          // Not derived from these guardians: dropped.
          {
            accountAddress: "0x00000000000000000000000000000000000000aa",
            accountIndex: 0,
            credentialIdHash: credential.credentialIdHash,
            factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId,
            publicKey: credential.publicKey,
            recoveryGuardians
          },
          // Derived, but this wallet isn't among its guardians: dropped.
          {
            accountAddress: account,
            accountIndex: 1,
            credentialIdHash: credential.credentialIdHash,
            factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId,
            publicKey: credential.publicKey,
            recoveryGuardians: {
              guardians: [{ address: friend.address, weight: 1 }],
              threshold: 1
            }
          },
          { accountAddress: "malformed" }
        ]
      })
    }) as typeof fetch
    const accounts = await lookupSliceWalletRecoveryWalletAccounts({
      chainId: base.id,
      fetch: fetchImpl,
      signMessage: (message) => wallet.signMessage({ message }),
      signerAddress: wallet.address
    })
    expect(accounts).toEqual([
      {
        account,
        creation: {
          accountIndex: 1,
          credentialIdHash: credential.credentialIdHash,
          credentialPublicKey: credential.publicKey,
          factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId,
          initConfig
        },
        recoveryGuardians
      }
    ])
    expect(requests.map(({ path }) => path)).toEqual([
      "/v1/registry/recovery-accounts/challenges",
      "/v1/registry/recovery-accounts"
    ])
    const lookup = requests[1]?.body
    expect(lookup?.challenge).toBe(challenge)
    expect(lookup?.guardianAddress).toBe(wallet.address)
    expect(
      await recoverMessageAddress({
        message: formatSliceWalletRecoveryWalletLookup({
          chainId: base.id,
          challenge,
          issuedAt: new Date(issuedAt),
          guardianAddress: wallet.address
        }),
        signature: lookup?.signature as Hex
      })
    ).toBe(wallet.address)
  })

  it("derives an account from its creation when its guardians were added or changed later", async () => {
    const others = normalizeSliceWalletRecoveryGuardians({
      guardians: [{ address: friend.address, weight: 1 }],
      threshold: 1
    })
    const creations = [null, others]
    const expected = await Promise.all(
      creations.map(async (created) => {
        const initConfig = created
          ? (
              await buildRecoveryPermissionInitConfig({
                chainId: base.id,
                recoveryGuardians: created
              })
            ).initConfig
          : []
        return {
          account: predictSliceWalletKernelAccountAddressFromInitConfig({
            chainId: base.id,
            credential,
            initConfig
          }),
          creation: {
            accountIndex: 0,
            credentialIdHash: credential.credentialIdHash,
            credentialPublicKey: credential.publicKey,
            factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId,
            initConfig
          },
          recoveryGuardians
        }
      })
    )
    const row = (accountAddress: Hex, created: typeof others | null) => ({
      accountAddress,
      accountIndex: 0,
      creationRecoveryGuardians: created,
      credentialIdHash: credential.credentialIdHash,
      factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId,
      publicKey: credential.publicKey,
      recoveryGuardians
    })
    const accounts = await lookupSliceWalletRecoveryWalletAccounts({
      chainId: base.id,
      fetch: (async (input: URL | RequestInfo) =>
        Response.json(
          String(input).endsWith("/challenges")
            ? { issuedAt, challenge: `0x${"0c".repeat(32)}` }
            : {
                accounts: [
                  ...expected.map(({ account }, at) =>
                    row(account, creations[at] ?? null)
                  ),
                  // Another creation than the one its address derives from.
                  row(expected[0]?.account as Hex, others)
                ]
              }
        )) as typeof fetch,
      signMessage: (message) => wallet.signMessage({ message }),
      signerAddress: wallet.address
    })
    expect(accounts).toEqual(expected)
  })
})
