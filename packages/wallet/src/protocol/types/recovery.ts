import type { Address, Hex } from "viem"
import type { SliceWalletRegisteredRootCredential } from "./account"
import type { SliceKernelPolicy } from "./kernel"

export type SliceTimelockPolicyParameters = {
  delaySec?: number
  expirationSec?: number
  guardian?: Address
  policyAddress?: Address
}

export type SliceTimelockPolicy = SliceKernelPolicy & {
  sliceTimelockPolicyParams: {
    delaySec: number
    expirationSec: number
    guardian: Address
    policyAddress: Address
    type: "slice-timelock"
  }
}

/**
 * One guardian of a recovery, by its signer id in WeightedSigner: a
 * wallet's address, or for a key the low 20 bytes of the keccak of its
 * verifier and key (`getSliceWalletSignerId`), a leanSPHINCS key's or a
 * composite key's.
 * Its weight counts toward the threshold.
 */
export type SliceWalletRecoveryGuardian = {
  address: Address
  weight: number
}

/**
 * Who can recover an account: any guardians whose weights together reach
 * the threshold. A recovery code alone is a single guardian of weight 1
 * with threshold 1. Canonical when the guardians are in ascending id order.
 */
export type SliceWalletRecoveryGuardians = {
  guardians: readonly SliceWalletRecoveryGuardian[]
  threshold: number
}

/**
 * A guardian Slice ID sets up, by its keys, each one guardian
 * (`getSliceWalletRecoveryGuardianId`): a recovery code (its leanSPHINCS
 * public key, signing alone under its leanSPHINCS verifier, the current
 * deployment's unless `verifier` names another), a passkey (its owner's key,
 * the passkey's and the leanSPHINCS key from its PRF, both signing as an
 * owner's do, under the verifiers the key names, salted with its set's
 * recovery key: `getSliceWalletRecoveryPasskeyGuardianKey`), or a wallet
 * (its address).
 */
export type SliceWalletRecoveryGuardianKey =
  | { kind: "recovery-code"; leanSphincs: Hex; verifier?: Address }
  | { kind: "passkey"; publicKey: Hex }
  | { address: Address; kind: "wallet" }

/**
 * Where one generation of a recovery configuration stands for an account on
 * a chain (`readSliceWalletRecoveryGenerations`): installed there, another
 * permission at its id (`foreign`), never used, or used and removed, which
 * no install can undo.
 */
export type SliceWalletRecoveryGeneration = {
  generation: number
  permissionId: Hex
  state: "foreign" | "fresh" | "installed" | "retired"
}

/**
 * A guardian's approval, checked against the guardian it should come from
 * (its signer id). Approvals sign a recovery's `Proposal`; the finalizer
 * signs its `WeightedUserOperation`. The approval is in WeightedSigner's
 * packed form, its kind first: a wallet's signature
 * (`encodeSliceWalletSecp256k1Approval`) or a key's, with its verifier and
 * key (`encodeSliceWalletKeyApproval`), a composite key's composite
 * signature among them.
 */
export type SliceWalletRecoveryGuardianSignature = {
  approval: Hex
  guardian: Address
}

/** The operation fields a guardian's approval covers: everything but gas. */
export type SliceWalletRecoveryApprovalOperation = {
  callData: Hex
  nonce: bigint
  sender: Address
}

export type PredictSliceWalletKernelAccountAddressParameters = {
  chainId: number
  credential: SliceWalletRegisteredRootCredential
  factoryVersion?: string
  index?: bigint
  recoveryGuardians: SliceWalletRecoveryGuardians
}
