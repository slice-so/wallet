import {
  type Address,
  bytesToHex,
  type Hex,
  hashMessage,
  hashTypedData,
  hexToBytes,
  isHex,
  size
} from "viem"
import {
  requireSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsCurrentVerifier
} from "./protocol/leanSphincs"
import { getSliceWalletSignerId } from "./protocol/ownerKey"
import {
  formatSliceWalletRecoveryWalletLookup,
  type getSliceWalletRecoveryApprovalTypedData,
  type getSliceWalletRecoveryFinalizationTypedData
} from "./protocol/recoveryGuardians"
import { encodeSliceWalletSessionSigner } from "./protocol/sessionKey"
import type { SliceWalletLeanSphincsSigner } from "./protocol/types/leanSphincs"
import { encodeSliceWalletKeyApproval } from "./protocol/weightedApproval"

/*
 * A recovery code's key. The code holds one random seed; its leanSPHINCS
 * key's seed derives from it by HKDF-SHA-256 under the key's label.
 */
const label = new TextEncoder().encode(
  "Slice ID recovery code: quantum-safe key"
)

/** A new recovery code's seed: 32 random bytes. */
export const createSliceWalletRecoverySeed = (): Hex =>
  bytesToHex(crypto.getRandomValues(new Uint8Array(32)))

/** The leanSPHINCS seed a recovery code's seed gives, under its label. */
export const deriveSliceWalletRecoveryLeanSphincsSeed = async (
  recoverySeed: Hex
) => {
  if (!isHex(recoverySeed, { strict: true }) || size(recoverySeed) !== 32)
    throw new Error("Recovery seed is invalid.")
  const material = await crypto.subtle.importKey(
    "raw",
    new Uint8Array(hexToBytes(recoverySeed)),
    "HKDF",
    false,
    ["deriveBits"]
  )
  return new Uint8Array(
    await crypto.subtle.deriveBits(
      { hash: "SHA-256", info: label, name: "HKDF", salt: new Uint8Array(32) },
      material,
      256
    )
  )
}

/**
 * A recovery code's guardian, ready to sign: its leanSPHINCS key, an
 * ERC-7913 signer under the code's leanSPHINCS verifier (`verifier`, the
 * current deployment's by default; `encodeSliceWalletSessionSigner`),
 * signed with the leanSPHINCS signer for it (`leanSphincs`). Its id is
 * `getSliceWalletRecoveryGuardianId` of
 * `{ kind: "recovery-code", leanSphincs: leanSphincsKey, verifier }`. It
 * never pays: the host's payer sends every transaction. The secret stays in
 * this closure.
 */
export const createSliceWalletRecoveryCodeSigner = async ({
  leanSphincs,
  recoverySeed,
  verifier
}: {
  leanSphincs: SliceWalletLeanSphincsSigner
  recoverySeed: Hex
  /** The code's verifier (`parseSliceWalletRecoveryCode`'s). */
  verifier?: Address
}) => {
  const { keyBytes, signatureBytes } = requireSliceWalletLeanSphincsProfile(
    verifier ?? sliceWalletLeanSphincsCurrentVerifier
  )
  const seed = await deriveSliceWalletRecoveryLeanSphincsSeed(recoverySeed)
  const publicKey = leanSphincs.publicKey(seed)
  // A signer of another leanSPHINCS variant than the code's verifier would
  // sign what only the chain refuses.
  if (publicKey.length !== keyBytes)
    throw new Error(
      "This leanSPHINCS signer isn't the recovery code's variant."
    )
  const leanSphincsKey = bytesToHex(publicKey)
  const signer = encodeSliceWalletSessionSigner(leanSphincsKey, verifier)
  const sign = (hash: Hex) => {
    const signature = leanSphincs.sign({
      message: hexToBytes(hash),
      publicKey,
      seed
    })
    if (signature.length !== signatureBytes)
      throw new Error(
        "This leanSPHINCS signer isn't the recovery code's variant."
      )
    return bytesToHex(signature)
  }
  return {
    /** Approve the exact recovery lookup message, outside the onchain approval domain. */
    signLookup: (chainId: number, challenge: Hex, issuedAt: Date) => {
      if (
        !Number.isSafeInteger(chainId) ||
        chainId < 1 ||
        !isHex(challenge, { strict: true }) ||
        challenge.length !== 66
      )
        throw new Error("Invalid recovery lookup challenge.")
      return sign(
        hashMessage(
          formatSliceWalletRecoveryWalletLookup({
            chainId,
            challenge,
            issuedAt,
            guardianAddress: getSliceWalletSignerId(signer)
          })
        )
      )
    },
    approve: async (
      typedData:
        | ReturnType<typeof getSliceWalletRecoveryApprovalTypedData>
        | ReturnType<typeof getSliceWalletRecoveryFinalizationTypedData>
    ): Promise<Hex> =>
      encodeSliceWalletKeyApproval({
        signature: sign(
          hashTypedData(typedData as Parameters<typeof hashTypedData>[0])
        ),
        signer
      }),
    /** The leanSPHINCS public key, of its verifier's size. */
    leanSphincsKey,
    /** The verifier it signs under, where it isn't the current deployment's. */
    ...(verifier === undefined ? {} : { verifier })
  }
}
