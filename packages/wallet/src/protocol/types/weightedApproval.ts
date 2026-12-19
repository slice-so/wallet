/**
 * What the weighted modules' approvals share: WeightedValidator's (the
 * root's owners) and WeightedSigner's (a permission's signers, recovery's
 * guardians among them). Both verify the same packed approvals, under an
 * EIP-712 domain of their own name, and both bind every approval to a hash
 * of their install data (`binding`): WeightedValidator's install hash, which
 * adding or removing an owner keeps and setting the threshold or raising a
 * weight rekeys, and WeightedSigner's configuration hash.
 */
export type SliceWalletWeightedModule = "WeightedSigner" | "WeightedValidator"
