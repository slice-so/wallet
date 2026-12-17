import { Base64 } from "ox"
import {
  bytesToHex,
  concat,
  type Hex,
  hexToBigInt,
  keccak256,
  numberToHex,
  size,
  slice
} from "viem"
import { sliceWalletLeanSphincsKeyBytes } from "./protocol/leanSphincs"
import { readSliceWalletLocalOwnerKey } from "./protocol/localOwner"
import { readSliceWalletOwnerKey } from "./protocol/ownerKey"

export const recoveryLinkCheckLength = 4
export const recoveryShortKeyBytes = 65 + sliceWalletLeanSphincsKeyBytes

export const toBase64Url = (bytes: Uint8Array) =>
  Base64.fromBytes(bytes, { pad: false, url: true })

export const fromBase64Url = (value: string) => {
  if (!/^[A-Za-z0-9_-]+$/.test(value)) throw new Error("Not base64url.")
  return Base64.toBytes(value.replaceAll("-", "+").replaceAll("_", "/"))
}

/** Detects accidental damage; the account's signature supplies authorization. */
export const check = (...parts: Hex[]) =>
  slice(keccak256(concat(parts)), 0, recoveryLinkCheckLength)

export const uint = (value: bigint | number, bytes: number) =>
  numberToHex(value, { size: bytes })

// A full owner signer includes its verifiers and optional salt. Its length
// varies, unlike the short key in the compact request and finish formats.
// A local owner's signer is shorter than that key: a verifier and its key.
export const encodeRecoverySigner = (key: Hex) => {
  if (readSliceWalletLocalOwnerKey(key) === null) readSliceWalletOwnerKey(key)
  return concat([uint(size(key), 1), key])
}

export const readRecoverySigner = (read: ReturnType<typeof reader>) => {
  const key = read.hex(Number(read.uint(1)))
  if (readSliceWalletLocalOwnerKey(key) !== null) return key
  if (size(key) <= recoveryShortKeyBytes)
    throw new Error("Expected a full owner signer.")
  readSliceWalletOwnerKey(key)
  return key
}

/** A byte reader that refuses reading past the end. */
export const reader = (bytes: Uint8Array) => {
  let offset = 0
  const take = (length: number) => {
    if (offset + length > bytes.length) throw new Error("Too short.")
    const part = bytes.slice(offset, offset + length)
    offset += length
    return part
  }
  return {
    done: () => offset === bytes.length,
    hex: (length: number) => bytesToHex(take(length)),
    take,
    uint: (length: number) => hexToBigInt(bytesToHex(take(length)))
  }
}
