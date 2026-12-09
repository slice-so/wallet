import type { Address } from "viem"
import {
  resolveSliceWalletDeploymentProfile,
  sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
} from "../protocol/kernel/deploymentProfiles"
import { createSliceWalletLeanSphincsSigner } from "../protocol/leanSphincsSigner"
import type { SliceWalletLeanSphincsRunner } from "../protocol/types/leanSphincs"

/** The rehearsal profile's leanSPHINCS verifier, which isn't r1's. */
export const rehearsalLeanSphincsVerifier = resolveSliceWalletDeploymentProfile(
  sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
).addresses.leanSphincsVerifier

/**
 * A runner signing with the embedded signer under the verifier each call
 * names, recording the verifiers it signed under.
 */
export const createRecordingLeanSphincsRunner = async () => {
  const wasm = await Bun.file(
    new URL("../../lean-sphincs/signer.wasm", import.meta.url)
  ).arrayBuffer()
  const signedUnder: Address[] = []
  const runner: SliceWalletLeanSphincsRunner = {
    publicKey: async (seed, verifier) =>
      (await createSliceWalletLeanSphincsSigner(wasm, verifier)).publicKey(
        seed
      ),
    sign: async ({ verifier, ...input }) => {
      signedUnder.push(verifier)
      return (await createSliceWalletLeanSphincsSigner(wasm, verifier)).sign(
        input
      )
    }
  }
  return { runner, signedUnder }
}
