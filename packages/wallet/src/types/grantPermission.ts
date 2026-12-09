import type { Address, Hex } from "viem"

/** The audiences and scopes a permission's grants may hold. */
export type SliceWalletGrantAudienceScopes = readonly {
  audience: string
  scopes: readonly string[]
}[]

/** The bounds GrantSignaturePolicy holds every grant to, beside its lists. */
export type SliceWalletGrantLimits = {
  /** The longest a grant may last, in seconds. */
  maxSessionSeconds: number
  /** The longest a request under a grant may stay valid, at least 1. */
  maxRequestValiditySeconds: number
  /** How many links a grant may add below it. */
  maxRemainingDelegations: number
}

/**
 * What a sign-in permission's grants carry until it is installed: the
 * bootstrap factory's `deployAndCall` of the account's creation, then
 * Kernel's `installModule` with the root's approval
 * (`getSliceWalletSignInPermissionPreparation`).
 */
export type SliceWalletSignInPermissionPreparation = {
  address: Address
  data: Hex
}
