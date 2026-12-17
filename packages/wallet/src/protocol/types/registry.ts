import type { Address, Hex } from "viem"
import type { SliceWalletRecoveryGuardians } from "./recovery"

export type SliceWalletCredentialRegistrationKind =
  | "added"
  | "existing_account"
  | "initial"
  | "sub_account"

export type SliceWalletCredentialProof = {
  authenticatorData: Hex
  clientDataJSON: string
  r: string
  s: string
  userVerificationRequired: true
}

export type RegisterSliceWalletCredentialInput = {
  accountAddress?: Address
  accountFactory?: Address
  accountFactoryData?: Hex
  accountIndex: number
  challenge: Hex
  chainId: number
  credentialId: string
  credentialProof: SliceWalletCredentialProof
  factoryVersion?: string
  /** The creation's local owners, each with its own approval of the registration. */
  localOwners?: readonly { publicKey: Hex; approval: Hex }[]
  publicKey: Hex
  recoveryGuardians?: SliceWalletRecoveryGuardians
  /**
   * The signers of `recoveryGuardians`' key guardians
   * (`getSliceWalletRecoveryGuardianSigner`): the registry keeps them, and
   * counts a guardian with none as an Ethereum key.
   */
  recoveryGuardianSigners?: readonly Hex[]
  registrationKind: SliceWalletCredentialRegistrationKind
  rootSignature?: Hex
}

/** A local owner proves possession without a WebAuthn credential. */
export type RegisterSliceWalletLocalOwnerInput = Pick<
  RegisterSliceWalletCredentialInput,
  "accountIndex" | "chainId" | "challenge" | "publicKey"
> & { approval: Hex } & (
    | {
        registrationKind: "initial"
        recoveryGuardians: SliceWalletRecoveryGuardians
        recoveryGuardianSigners: readonly Hex[]
        localOwners?: RegisterSliceWalletCredentialInput["localOwners"]
        accountAddress?: never
        factoryVersion?: never
      }
    | {
        registrationKind: "added"
        accountAddress: Address
        factoryVersion: string
        localOwners?: never
        recoveryGuardians?: never
        recoveryGuardianSigners?: never
      }
    | {
        /** The key a recovery made the account's root, which signs its registration. */
        registrationKind: "existing_account"
        accountAddress: Address
        factoryVersion: string
        rootSignature: Hex
        localOwners?: never
        recoveryGuardians?: never
        recoveryGuardianSigners?: never
      }
  )
