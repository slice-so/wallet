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
  creationLocalSigner?: Hex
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
