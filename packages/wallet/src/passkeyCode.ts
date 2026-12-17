import { bytesToHex, type Hex, hexToBytes, sha256 } from "viem"
import { isRecoveryOwnerKey } from "./recoveryReplacement"

const alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

/**
 * A code two people compare out loud: the first 80 bits of `bytes`' SHA-256,
 * as 16 Crockford base32 characters in four groups of four.
 */
export const getSliceWalletComparisonCode = (bytes: Uint8Array): string => {
  const prefix = BigInt(sha256(bytes).slice(0, 22))
  let code = ""
  for (let shift = 75n; shift >= 0n; shift -= 5n)
    code += alphabet[Number((prefix >> shift) & 31n)]
  return [0, 4, 8, 12].map((start) => code.slice(start, start + 4)).join("-")
}

/** A code to compare the same key on two devices: a passkey's, or a local owner's signer. */
export const getSliceWalletPasskeyCode = (publicKey: Hex): string => {
  const bytes = hexToBytes(publicKey)
  if (!isRecoveryOwnerKey(bytesToHex(bytes)))
    throw new Error("Expected an uncompressed P-256 passkey public key.")
  return getSliceWalletComparisonCode(bytes)
}
