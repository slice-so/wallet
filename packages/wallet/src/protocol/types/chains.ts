import type { Address, Chain, Hex } from "viem"

export type SliceWalletContractDeployment = {
  readonly address: Address
  readonly initCodeHash?: Hex
  readonly runtimeCodeHash: Hex | null
  readonly version?: string
}

/**
 * Slice's Kernel Staker: upstream's Staker constructed with Slice's owner, so
 * its address depends on the owner. Null until the owner exists; local Anvil
 * uses Anvil's first account.
 */
export type SliceWalletStakerDeployment = {
  readonly address: Address | null
  readonly initCodeHash: Hex | null
  readonly owner: Address | null
  readonly runtimeCodeHash: Hex | null
}

/**
 * One of Slice's modules that log for wallet accounts, with the block it was
 * deployed at, where Slice's indexer reads its events from; null on a chain
 * where it isn't deployed.
 */
export type SliceWalletLoggingContractDeployment =
  SliceWalletContractDeployment & {
    readonly deploymentBlock: number | null
    /**
     * The addresses it had in earlier releases on this chain, each with the
     * block it was deployed at: accounts that installed one keep logging
     * from it, and the indexer follows every one.
     */
    readonly superseded: readonly {
      readonly address: Address
      readonly deploymentBlock: number
    }[]
  }

export type SliceWalletContractDeployments = {
  /** The verifier of owners' composite keys, CompositeKeyVerifier. */
  readonly compositeKeyVerifier: SliceWalletContractDeployment
  readonly cosignedSessionSigner: SliceWalletContractDeployment
  readonly domainSignaturePolicy: SliceWalletLoggingContractDeployment
  readonly erc6492BootstrapFactory: SliceWalletContractDeployment
  readonly entryPoint: SliceWalletContractDeployment & {
    readonly version: "0.9"
  }
  readonly kernelFactory: SliceWalletContractDeployment
  /** The leanSPHINCS verifier owners sign under, LeanSphincsAdapter. */
  readonly leanSphincsAdapter: SliceWalletContractDeployment
  /**
   * The leanSPHINCS verifier LeanSphincsAdapter calls (`ethereum/lean-sphincs`),
   * deployed from its bytecode, on development chains alone until its audit.
   */
  readonly leanSphincsVerifier: SliceWalletContractDeployment
  readonly kernelImmutableEcdsa: SliceWalletContractDeployment
  readonly kernelImplementation: SliceWalletContractDeployment & {
    readonly version: "0.4.0"
  }
  readonly gasPolicy: SliceWalletLoggingContractDeployment
  readonly grantSignaturePolicy: SliceWalletLoggingContractDeployment
  readonly p256KeyVerifier: SliceWalletContractDeployment
  readonly p256Verifier: SliceWalletContractDeployment
  readonly parentExecutor: SliceWalletLoggingContractDeployment
  readonly rateLimitPolicy: SliceWalletContractDeployment
  readonly scopedCallPolicy: SliceWalletLoggingContractDeployment
  readonly denySignaturePolicy: SliceWalletContractDeployment
  readonly slicerRegistryHook: SliceWalletContractDeployment
  readonly sliceStaker: SliceWalletStakerDeployment
  readonly soladyP256Verifier: SliceWalletContractDeployment
  readonly spendingLimitHook: SliceWalletLoggingContractDeployment
  readonly timelockPolicy: SliceWalletLoggingContractDeployment
  readonly storeScopePolicy: SliceWalletContractDeployment
  readonly timestampPolicy: SliceWalletContractDeployment
  readonly webAuthnSigner: SliceWalletContractDeployment
  readonly weightedSigner: SliceWalletLoggingContractDeployment
  readonly weightedValidator: SliceWalletLoggingContractDeployment
}

export type SliceWalletExecutionSafetyEnvelope = {
  readonly maxCallGasLimit: bigint
  readonly maxFeePerGas: bigint
  readonly maxNativeCostWei: bigint
  readonly maxPaymasterPostOpGasLimit: bigint
  readonly maxPaymasterVerificationGasLimit: bigint
  readonly maxPrefundWei: bigint
  readonly maxPreVerificationGas: bigint
  readonly maxPriorityFeePerGas: bigint
  readonly maxVerificationGasLimit: bigint
}

export type SliceWalletFundingPolicy = {
  readonly defaultPath: "self-funded-or-request-paymaster"
  readonly sliceSponsorshipForExternalOrigins: false
  readonly sponsoredSecurityOperations: readonly (
    | "passkey-add"
    | "passkey-remove"
    | "recovery-cancel"
    | "session-install"
  )[]
}

export type SliceWalletChainManifest = {
  readonly admitted: boolean
  readonly appPermissions: {
    /**
     * What an app permission's operations may cost the account in all when
     * the app names no fee limit, in wei.
     */
    readonly defaultFeeLimitWei: bigint
  }
  readonly authorityAdmission: {
    readonly checkout: boolean
    readonly generic: boolean
    readonly management: boolean
    readonly storeScopedManagement: boolean
  }
  readonly chain: Chain
  readonly contracts: SliceWalletContractDeployments
  readonly defaultTransports: {
    readonly bundlerUrl: string
    readonly paymasterUrl: string
    readonly rpcUrl: string
  }
  readonly executionSafety: SliceWalletExecutionSafetyEnvelope
  readonly funding: SliceWalletFundingPolicy
  readonly rip7212Available: boolean
}
