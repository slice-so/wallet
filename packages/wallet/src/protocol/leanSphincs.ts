import { type Address, getAddress, isAddress } from "viem"
import {
  resolveSliceWalletDeploymentProfile,
  sliceWalletCurrentDeploymentProfileId,
  sliceWalletKernelV4Ep09R1DeploymentProfileId
} from "./kernel/deploymentProfiles"
import type { SliceWalletLeanSphincsProfile } from "./types/leanSphincs"

/**
 * Slice's LeanSphincsAdapter, over the leanSPHINCS verifier
 * (`ethereum/lean-sphincs`): 92,629 gas a check measured through the adapter
 * (`LeanSphincsLibrary.t.sol`), with a margin.
 */
const leanSphincsProfile = Object.freeze({
  keyBytes: 36,
  seedLabel: "Slice ID leanSPHINCS: n18:h5.5.18:k16a10w16v36T340",
  signatureBytes: 5_646,
  signerWasm: "signer.wasm",
  verificationGas: 110_000n
}) satisfies SliceWalletLeanSphincsProfile

/**
 * The leanSPHINCS verifiers Slice knows, by address. Each key names its
 * verifier, and keys under different verifiers coexist.
 */
const verifierOf = (profileId: string) =>
  getAddress(
    resolveSliceWalletDeploymentProfile(profileId).addresses.leanSphincsAdapter
  )
const profiles: ReadonlyMap<Address, SliceWalletLeanSphincsProfile> = new Map<
  Address,
  SliceWalletLeanSphincsProfile
>([
  [verifierOf(sliceWalletKernelV4Ep09R1DeploymentProfileId), leanSphincsProfile]
])

/** The addresses of the leanSPHINCS verifiers Slice knows, checksummed. */
export const sliceWalletLeanSphincsVerifiers = Object.freeze([
  ...profiles.keys()
])

/**
 * The leanSPHINCS verifier at `verifier`: its key and signature sizes, the
 * gas of its check and its signer. Undefined for an address Slice
 * knows no leanSPHINCS verifier at, or anything that isn't an address. It
 * takes no chain: a verifier deployed only on development chains answers
 * too, and a chain where it has no code refuses its keys.
 */
export const getSliceWalletLeanSphincsProfile = (verifier: Address) =>
  isAddress(verifier, { strict: false })
    ? profiles.get(getAddress(verifier))
    : undefined

/**
 * The leanSPHINCS verifier at `verifier`, as `getSliceWalletLeanSphincsProfile`
 * gives it. It throws for an address Slice knows no leanSPHINCS verifier at.
 */
export const requireSliceWalletLeanSphincsProfile = (verifier: Address) => {
  const profile = getSliceWalletLeanSphincsProfile(verifier)
  if (profile === undefined)
    throw new Error(`No leanSPHINCS verifier Slice knows is at ${verifier}.`)
  return profile
}

/**
 * The current deployment's leanSPHINCS verifier (`sliceWalletOwnerVerifiers`
 * names it), checksummed: new keys are made under it. A key made before
 * keeps the verifier it names.
 */
export const sliceWalletLeanSphincsCurrentVerifier = getAddress(
  resolveSliceWalletDeploymentProfile(sliceWalletCurrentDeploymentProfileId)
    .addresses.leanSphincsAdapter
)

/** The current deployment's leanSPHINCS verifier's profile. */
export const sliceWalletLeanSphincsProfile =
  requireSliceWalletLeanSphincsProfile(sliceWalletLeanSphincsCurrentVerifier)

/** A key's bytes under the current deployment's leanSPHINCS verifier. */
export const sliceWalletLeanSphincsKeyBytes =
  sliceWalletLeanSphincsProfile.keyBytes
/** A signature's bytes under the current deployment's leanSPHINCS verifier. */
export const sliceWalletLeanSphincsSignatureBytes =
  sliceWalletLeanSphincsProfile.signatureBytes
