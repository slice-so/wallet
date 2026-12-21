import { type Address, type Hex, isAddressEqual } from "viem"
import { readSliceWalletRoot } from "../protocol/authorization"
import {
  getSliceWalletOwnerId,
  predictSliceWalletKernelAccountAddressFromInitConfig,
  readSliceWalletCreationOwners
} from "../protocol/index"
import { isSliceWalletRootOwner } from "../protocol/weightedRoot"
import { getSliceWalletRegistryRecoveryInitConfig } from "../recovery"
import type {
  SliceWalletPublicClient,
  SliceWalletRegistryCredential
} from "../types"

// A later owner can operate a deployed wallet, but never changes its factory input.
export const registryCreationOwners = (
  credential: SliceWalletRegistryCredential
) =>
  (credential.registrationKind === "added" ||
    credential.registrationKind === "existing_account") &&
  credential.creationOwners
    ? credential.creationOwners
    : readSliceWalletCreationOwners(credential)

export const deriveSliceWalletRegistryAccountAddress = async ({
  chainId,
  client,
  credential
}: Parameters<typeof getSliceWalletRegistryRecoveryInitConfig>[0]) => {
  const effectiveChainId = chainId ?? client.chain?.id ?? 8453
  const initConfig = await getSliceWalletRegistryRecoveryInitConfig({
    chainId: effectiveChainId,
    client,
    credential
  })
  return {
    address: predictSliceWalletKernelAccountAddressFromInitConfig({
      chainId: effectiveChainId,
      owners: registryCreationOwners(credential),
      factoryVersion: credential.factoryVersion,
      index: BigInt(credential.accountIndex),
      ...(initConfig === undefined ? {} : { initConfig })
    }),
    initConfig
  }
}

type CredentialKeys = Pick<
  SliceWalletRegistryCredential,
  "publicKey" | "ownerKey"
>

// Networks may apply the same key change at different times.
const credentialKeys = (
  { publicKey, ownerKey }: CredentialKeys,
  savedOwnerKey?: Hex
) => {
  const keys = [publicKey]
  for (const key of [ownerKey, savedOwnerKey]) {
    if (
      key &&
      !keys.some((candidate) => candidate.toLowerCase() === key.toLowerCase())
    )
      keys.push(key)
  }
  return keys
}

/**
 * The owners of a deployed account's root among `credential`'s, on the
 * client's chain: what `assertSliceWalletDeployedCredentialIdentity` reads.
 */
export const readSliceWalletCredentialOwnership = ({
  account,
  chainId,
  client,
  credential,
  savedOwnerKey
}: {
  account: Address
  chainId: number
  client: SliceWalletPublicClient
  credential: CredentialKeys
  savedOwnerKey?: Hex
}) =>
  readSliceWalletRoot({
    account,
    chainId,
    client,
    owners: credentialKeys(credential, savedOwnerKey).map((key) =>
      getSliceWalletOwnerId(key)
    )
  })

/**
 * A deployed account authenticates a credential that is an owner of its
 * root whose weight alone reaches the threshold: one approval of its is the
 * root's (`readSliceWalletCredentialOwnership`).
 */
export const assertSliceWalletDeployedCredentialIdentity = ({
  credential,
  root,
  savedOwnerKey
}: {
  credential: CredentialKeys
  savedOwnerKey?: Hex
  root: Awaited<ReturnType<typeof readSliceWalletCredentialOwnership>>
}) => {
  if (root.installHash === null)
    throw new Error("A Slice Wallet account must be deployed.")
  const key = credentialKeys(credential, savedOwnerKey).find((publicKey) =>
    isSliceWalletRootOwner({ owners: root.signers, publicKey })
  )
  if (!key)
    throw new Error(
      "Deployed Slice Wallet passkey does not match local metadata."
    )
  return key
}

export const assertSliceWalletRegistryAccountIdentity = async (
  parameters: Parameters<typeof deriveSliceWalletRegistryAccountAddress>[0] & {
    client: SliceWalletPublicClient
    savedOwnerKey?: Hex
  }
) => {
  const derived = await deriveSliceWalletRegistryAccountAddress(parameters)
  const { client, credential } = parameters
  if (
    credential.registrationKind === "existing_account" ||
    credential.registrationKind === "added"
  ) {
    // A recovery's passkey and one added after the account's creation keep
    // the account's original address. Their registry rows prove no
    // authority; its chain must hold this key as an owner.
    const matchedKey = assertSliceWalletDeployedCredentialIdentity({
      ...parameters,
      root: await readSliceWalletCredentialOwnership({
        ...parameters,
        account: credential.accountAddress,
        chainId: parameters.chainId ?? client.chain?.id ?? 8453
      })
    })
    return { ...derived, address: credential.accountAddress, matchedKey }
  }
  if (!isAddressEqual(derived.address, credential.accountAddress))
    throw new Error("Slice Wallet registry account does not match its root.")
  return derived
}
