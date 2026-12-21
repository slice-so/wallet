import { getSliceServiceOrigin } from "@slicekit/wallet/service-origins"
import {
  type Address,
  getAddress,
  type Hex,
  hexToBytes,
  isAddress,
  isAddressEqual,
  isHex
} from "viem"
import {
  predictSliceWalletKernelAccountAddressFromInitConfig,
  readSliceWalletCreationOwners
} from "../protocol/accountPrediction"
import { parseSliceWalletCreationOwners } from "../protocol/accountTarget"
import { resolveSliceWalletDeployment } from "../protocol/kernel/deploymentProfiles"
import { readSliceWalletLocalOwnerKey } from "../protocol/localOwner"
import {
  getSliceWalletSignerId,
  sliceWalletOwnerKeyPattern
} from "../protocol/ownerKey"
import {
  buildRecoveryPermissionInitConfig,
  parseSliceWalletRecoveryGuardians
} from "../protocol/recovery"
import { formatSliceWalletRecoveryWalletLookup } from "../protocol/recoveryGuardians"
import { encodeSliceWalletSessionSigner } from "../protocol/sessionKey"
import type { SliceWalletRegisteredRootCredential } from "../protocol/types/account"
import type { SliceWalletRecoveryGuardians } from "../protocol/types/recovery"
import { createSliceWalletRecoveryCodeSigner } from "../recoveryCodeKeys"
import { openRecoveryPhrase } from "../recoveryPhrase"
import type { SliceWalletRecoveryWalletAccount } from "../types/recoveryRuntime"

export { formatSliceWalletRecoveryWalletLookup }

const readJson = async (response: Response) => {
  if (!response.ok)
    throw new Error(
      `The Slice ID registry answered ${response.status} to the recovery lookup.`
    )
  return (await response.json()) as unknown
}

type RegistryRecoveryRow = {
  accountAddress: Address
  accountIndex: number
  creationOwners?: SliceWalletRegisteredRootCredential[]
  credentialIdHash: Hex
  factoryVersion: string
  creationLocalSigner?: Hex
  publicKey: Hex
  /**
   * The guardians its address derives from, where they changed since: null
   * for an account created with none.
   */
  creationRecoveryGuardians?: SliceWalletRecoveryGuardians | null
  recoveryGuardians: SliceWalletRecoveryGuardians
}

/** A registry row, or null when any field is not what recovery needs. */
const readRow = (value: unknown): RegistryRecoveryRow | null => {
  if (typeof value !== "object" || value === null) return null
  const row = value as Record<string, unknown>
  if (
    typeof row.accountAddress !== "string" ||
    !isAddress(row.accountAddress) ||
    !Number.isInteger(row.accountIndex) ||
    (row.accountIndex as number) < 0 ||
    (row.accountIndex as number) > 31 ||
    typeof row.credentialIdHash !== "string" ||
    !isHex(row.credentialIdHash, { strict: true }) ||
    hexToBytes(row.credentialIdHash).length !== 32 ||
    typeof row.factoryVersion !== "string" ||
    (row.creationLocalSigner !== undefined &&
      (typeof row.creationLocalSigner !== "string" ||
        !isHex(row.creationLocalSigner, { strict: true }))) ||
    typeof row.publicKey !== "string" ||
    !isHex(row.publicKey, { strict: true })
  )
    return null
  try {
    if (
      !sliceWalletOwnerKeyPattern.test(row.publicKey) &&
      !readSliceWalletLocalOwnerKey(row.publicKey)
    )
      return null
    return {
      ...(row.creationOwners !== undefined
        ? { creationOwners: parseSliceWalletCreationOwners(row.creationOwners) }
        : {}),
      accountAddress: row.accountAddress,
      accountIndex: row.accountIndex as number,
      credentialIdHash: row.credentialIdHash,
      factoryVersion: row.factoryVersion,
      ...(row.creationLocalSigner
        ? { creationLocalSigner: row.creationLocalSigner }
        : {}),
      publicKey: row.publicKey as Hex,
      ...(row.creationRecoveryGuardians === undefined
        ? {}
        : {
            creationRecoveryGuardians:
              row.creationRecoveryGuardians === null
                ? null
                : parseSliceWalletRecoveryGuardians(
                    row.creationRecoveryGuardians
                  )
          }),
      recoveryGuardians: parseSliceWalletRecoveryGuardians(
        row.recoveryGuardians
      )
    }
  } catch {
    return null
  }
}

/**
 * The accounts this wallet is a guardian of, since their creation or added
 * later, from the Slice ID registry, including those never deployed: a convenience that
 * fills in what a person could type (the account's address and its other
 * recovery wallets) and adds how the account was created, which lets
 * recovery deploy it where it has no code yet. Recovery never needs it. The
 * wallet signs a fresh challenge to prove it controls the address; each
 * answer's address is derived from its creation, and the chains check its
 * guardians before anything is signed, so the registry is not trusted.
 */
export const lookupSliceWalletRecoveryWalletAccounts = async ({
  chainId,
  fetch: fetchImpl,
  signMessage,
  signerAddress
}: {
  chainId: number
  fetch?: typeof fetch
  signMessage: (message: string) => Promise<Hex>
  signerAddress: Address
}) =>
  lookupRecoveryAccounts({
    chainId,
    ...(fetchImpl ? { fetch: fetchImpl } : {}),
    guardianAddress: getAddress(signerAddress),
    signChallenge: (challenge, issuedAt) =>
      signMessage(
        formatSliceWalletRecoveryWalletLookup({
          chainId,
          challenge,
          issuedAt,
          guardianAddress: signerAddress
        })
      )
  })

const lookupRecoveryAccounts = async ({
  chainId,
  fetch: fetchImpl = fetch,
  guardianAddress,
  signChallenge,
  signer
}: {
  chainId: number
  fetch?: typeof fetch
  guardianAddress: Address
  signChallenge: (challenge: Hex, issuedAt: Date) => Promise<Hex>
  signer?: Hex
}): Promise<SliceWalletRecoveryWalletAccount[]> => {
  const post = (path: string, body: object) =>
    fetchImpl(new URL(path, getSliceServiceOrigin("id")), {
      body: JSON.stringify(body),
      headers: { "content-type": "application/json" },
      method: "POST"
    }).then(readJson)
  const issued = (await post("/v1/registry/recovery-accounts/challenges", {
    chainId,
    guardianAddress
  })) as { challenge?: string; issuedAt?: string }
  if (
    typeof issued.challenge !== "string" ||
    !isHex(issued.challenge, { strict: true }) ||
    issued.challenge.length !== 66 ||
    typeof issued.issuedAt !== "string" ||
    !Number.isFinite(Date.parse(issued.issuedAt))
  )
    throw new Error("The Slice ID registry issued no recovery challenge.")
  const challenge = issued.challenge
  const signature = await signChallenge(challenge, new Date(issued.issuedAt))
  const answer = (await post("/v1/registry/recovery-accounts", {
    chainId,
    challenge,
    guardianAddress,
    ...(signer ? { signer } : {}),
    signature
  })) as { accounts?: unknown }
  if (!Array.isArray(answer.accounts))
    throw new Error("The Slice ID registry answered no recovery accounts.")
  const accounts: SliceWalletRecoveryWalletAccount[] = []
  for (const value of answer.accounts) {
    const row = readRow(value)
    // Only accounts this wallet guards.
    if (
      row === null ||
      !row.recoveryGuardians.guardians.some(({ address }) =>
        isAddressEqual(address, guardianAddress)
      )
    )
      continue
    try {
      const factoryVersion = resolveSliceWalletDeployment({
        chainId,
        factoryVersion: row.factoryVersion
      }).profile.id
      const credential = {
        credentialIdHash: row.credentialIdHash,
        ...(row.creationLocalSigner
          ? { creationLocalSigner: row.creationLocalSigner }
          : {}),
        publicKey: row.publicKey
      }
      const created =
        row.creationRecoveryGuardians === undefined
          ? row.recoveryGuardians
          : row.creationRecoveryGuardians
      const initConfig =
        created === null
          ? []
          : (
              await buildRecoveryPermissionInitConfig({
                chainId,
                factoryVersion,
                recoveryGuardians: created
              })
            ).initConfig
      const account = predictSliceWalletKernelAccountAddressFromInitConfig({
        chainId,
        owners: readSliceWalletCreationOwners(row),
        factoryVersion,
        index: BigInt(row.accountIndex),
        initConfig
      })
      // Only an account its creation derives is kept.
      if (!isAddressEqual(account, row.accountAddress)) continue
      accounts.push({
        account,
        creation: {
          accountIndex: row.accountIndex,
          ...(row.creationOwners ? { creationOwners: row.creationOwners } : {}),
          credentialIdHash: credential.credentialIdHash,
          ...(credential.creationLocalSigner
            ? { creationLocalSigner: credential.creationLocalSigner }
            : {}),
          credentialPublicKey: credential.publicKey,
          factoryVersion,
          initConfig
        },
        recoveryGuardians: row.recoveryGuardians
      })
    } catch {
      // An unknown deployment profile recovers nothing here.
    }
  }
  return accounts
}

/** Look up the accounts for one recovery seed without transmitting the seed. */
export const lookupSliceWalletRecoveryKeyAccounts = async ({
  chainId,
  fetch: fetchImpl,
  ...input
}: Parameters<typeof createSliceWalletRecoveryCodeSigner>[0] & {
  chainId: number
  fetch?: typeof fetch
}) => {
  const key = await createSliceWalletRecoveryCodeSigner(input)
  const signer = encodeSliceWalletSessionSigner(
    key.leanSphincsKey,
    key.verifier
  )
  return lookupRecoveryAccounts({
    chainId,
    ...(fetchImpl ? { fetch: fetchImpl } : {}),
    signer,
    guardianAddress: getSliceWalletSignerId(signer),
    signChallenge: async (challenge, issuedAt) =>
      key.signLookup(chainId, challenge, issuedAt)
  })
}

/** Stop at twenty consecutive unused positions. A failed lookup interrupts the search. */
export const lookupSliceWalletRecoveryPhraseAccounts = async ({
  phrase,
  signal,
  ...options
}: Omit<
  Parameters<typeof lookupSliceWalletRecoveryKeyAccounts>[0],
  "recoverySeed"
> & { phrase: string; signal?: AbortSignal }) => {
  const seed = await openRecoveryPhrase(phrase)
  const found: (SliceWalletRecoveryWalletAccount & { position: number })[] = []
  for (let position = 0, gap = 0; gap < 20; position++) {
    signal?.throwIfAborted()
    const accounts = await lookupSliceWalletRecoveryKeyAccounts({
      ...options,
      recoverySeed: await seed(position)
    })
    gap = accounts.length === 0 ? gap + 1 : 0
    for (const account of accounts) found.push({ ...account, position })
  }
  return found
}
