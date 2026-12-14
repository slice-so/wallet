import { getAddress, hexToBytes, isHex, size } from "viem"
import {
  getSliceWalletLeanSphincsProfile,
  requireSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsCurrentVerifier
} from "../leanSphincs"
import type * as leanSphincsLoader from "../leanSphincsLoader"
import {
  createFastTestLeanSphincsSigner,
  isFastTestLeanSphincsKey
} from "./fastLeanSphincsSigner"

/*
 * The leanSPHINCS loader a test runner's module mock puts in place of
 * `../leanSphincsLoader` (Bun: `./fastLeanSphincs.ts`; Vitest: each Worker
 * suite's setup file). Nothing imports it otherwise.
 */

/**
 * `real` with the fast stand-in `signer` as every verifier's signer: keys are
 * made and sign with it, and its keys verify with it. Any other key verifies
 * with the real signer, after the same checks. A `wasm` a caller passes still
 * loads, so one that can't fails as it would.
 */
export const createFastTestLeanSphincsLoader = (
  real: typeof leanSphincsLoader,
  signer = createFastTestLeanSphincsSigner()
): typeof leanSphincsLoader => {
  // Taken now: Bun's module mock replaces the real module's exports in place.
  const loadRealSigner = real.loadLeanSphincsSigner
  const loadLeanSphincsSigner: typeof real.loadLeanSphincsSigner = async (
    verifier,
    wasm
  ) => {
    requireSliceWalletLeanSphincsProfile(verifier)
    if (wasm !== undefined) await loadRealSigner(verifier, wasm)
    return signer
  }
  const verifySliceWalletLeanSphincs: typeof real.verifySliceWalletLeanSphincs =
    async ({
      leanSphincs,
      message,
      publicKey,
      signature,
      verifier = sliceWalletLeanSphincsCurrentVerifier
    }) => {
      const profile = getSliceWalletLeanSphincsProfile(verifier)
      if (
        profile === undefined ||
        ![message, publicKey, signature].every((value) =>
          isHex(value, { strict: true })
        ) ||
        size(message) !== 32 ||
        size(publicKey) !== profile.keyBytes ||
        size(signature) !== profile.signatureBytes
      )
        return false
      const key = hexToBytes(publicKey)
      const load = isFastTestLeanSphincsKey(key)
        ? loadLeanSphincsSigner
        : loadRealSigner
      const verifying = await load(getAddress(verifier), leanSphincs?.wasm)
      return verifying.verify({
        message: hexToBytes(message),
        publicKey: key,
        signature: hexToBytes(signature)
      })
    }
  return { ...real, loadLeanSphincsSigner, verifySliceWalletLeanSphincs }
}
