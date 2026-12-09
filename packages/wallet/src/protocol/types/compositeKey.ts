import type { Address, Hex } from "viem"

/**
 * The verifiers an owner's ERC-7913 signer names: its composite key's
 * (CompositeKeyVerifier), its passkey's (P256KeyVerifier) and its
 * leanSPHINCS key's. Each is one of a released deployment profile's.
 */
export type SliceWalletOwnerVerifiers = {
  composite: Address
  leanSphincs: Address
  passkey: Address
}

/**
 * An owner's key read (`readSliceWalletOwnerKey`): its passkey's
 * uncompressed P-256 key, its leanSPHINCS key, the salt its composite key
 * ends with (`0x` for none), and the verifiers it names.
 */
export type SliceWalletOwnerKeyParts = {
  leanSphincs: Hex
  passkey: Hex
  salt: Hex
  verifiers: SliceWalletOwnerVerifiers
}

/**
 * A composite key's parts (`encodeSliceWalletCompositeKey`): `threshold` of
 * its `members` must sign, each an Ethereum address (20 bytes) or an
 * ERC-7913 signer (a verifier's address, then its key), a composite key's
 * among them; `salt`, any bytes, only tells two keys of the same members
 * apart.
 */
export type SliceWalletCompositeKey = {
  members: readonly Hex[]
  salt?: Hex
  threshold: number
}

/** One member's signature in a composite signature: its index in the key. */
export type SliceWalletCompositeSignatureEntry = {
  index: number
  signature: Hex
}
