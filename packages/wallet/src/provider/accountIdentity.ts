import { type Address, isAddressEqual } from "viem"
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
const credentialKeys = ({ publicKey, ownerKey }: CredentialKeys) =>
  ownerKey && ownerKey.toLowerCase() !== publicKey.toLowerCase()
    ? [publicKey, ownerKey]
    : [publicKey]

/**
 * The owners of a deployed account's root among `credential`'s, on the
 * client's chain: what `assertSliceWalletDeployedCredentialIdentity` reads.
 */
export const readSliceWalletCredentialOwnership = ({
  account,
  chainId,
  client,
  credential
}: {
  account: Address
  chainId: number
  client: SliceWalletPublicClient
  credential: CredentialKeys
}) =>
  readSliceWalletRoot({
    account,
    chainId,
    client,
    owners: credentialKeys(credential).map((key) => getSliceWalletOwnerId(key))
  })

/**
 * A deployed account authenticates a credential that is an owner of its
 * root whose weight alone reaches the threshold: one approval of its is the
 * root's (`readSliceWalletCredentialOwnership`).
 */
export const assertSliceWalletDeployedCredentialIdentity = ({
  credential,
  root
}: {
  credential: CredentialKeys
  root: Awaited<ReturnType<typeof readSliceWalletCredentialOwnership>>
}) => {
  if (root.installHash === null)
    throw new Error("A Slice Wallet account must be deployed.")
  if (
    !credentialKeys(credential).some((publicKey) =>
      isSliceWalletRootOwner({ owners: root.signers, publicKey })
    )
  )
    throw new Error(
      "Deployed Slice Wallet passkey does not match local metadata."
    )
}

export const assertSliceWalletRegistryAccountIdentity = async (
  parameters: Parameters<typeof deriveSliceWalletRegistryAccountAddress>[0] & {
    client: SliceWalletPublicClient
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
    assertSliceWalletDeployedCredentialIdentity({
      credential,
      root: await readSliceWalletCredentialOwnership({
        account: credential.accountAddress,
        chainId: parameters.chainId ?? client.chain?.id ?? 8453,
        client,
        credential
      })
    })
    return { ...derived, address: credential.accountAddress }
  }
  if (!isAddressEqual(derived.address, credential.accountAddress))
    throw new Error("Slice Wallet registry account does not match its root.")
  return derived
}
