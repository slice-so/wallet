import type {
  Abi,
  Address,
  Chain,
  Client,
  Hex,
  JsonRpcAccount,
  LocalAccount,
  SignableMessage,
  Transport,
  TypedDataDefinition
} from "viem"
import type {
  SmartAccount,
  SmartAccountImplementation,
  UserOperation
} from "viem/account-abstraction"

export type SliceKernelClient = Client<
  Transport,
  Chain | undefined,
  JsonRpcAccount | LocalAccount | undefined
>

export type SliceKernelCall = { data?: Hex; to: Address; value?: bigint }

export type SliceKernelInstall = {
  internalData: Hex
  module: Address
  moduleData: Hex
  moduleType: bigint
}

export type SliceWalletKernelTypedDataValue =
  | bigint
  | boolean
  | null
  | number
  | string
  | readonly SliceWalletKernelTypedDataValue[]
  | { readonly [key: string]: SliceWalletKernelTypedDataValue }

export type SliceWalletKernelTypedData = {
  domain: {
    chainId?: number
    name?: string
    salt?: Hex
    verifyingContract?: Address
    version?: string
  }
  message: { readonly [key: string]: SliceWalletKernelTypedDataValue }
  primaryType: string
  types: Readonly<
    Record<string, readonly { readonly name: string; readonly type: string }[]>
  >
}

export type SliceKernelSignatureContext =
  | {
      message: SignableMessage
      purpose: "message"
      typedData: SliceWalletKernelTypedData
    }
  | {
      purpose: "typed_data"
      source: TypedDataDefinition
      typedData: SliceWalletKernelTypedData
    }
  | {
      purpose: "user_operation"
      userOperation: UserOperation<"0.9">
    }

export type SliceKernelValidator = {
  address: Address
  getEnableData: () => Promise<Hex>
  getStubSignature: () => Promise<Hex>
  /**
   * The verification gas its signature takes, where an estimate with the stub
   * one falls short: with the account's creation, or null once deployed.
   */
  getVerificationGas?: (
    creation: readonly { module: Address; moduleData: Hex }[] | null
  ) => bigint
  signHash: (hash: Hex, context: SliceKernelSignatureContext) => Promise<Hex>
}

export type SliceKernelModularSignerData = {
  address: Address
  data: Hex
}

export type SliceKernelModularSigner = SliceKernelModularSignerData & {
  account: LocalAccount
  stubSignature: Hex
}

export type SliceKernelPolicy = {
  address: Address
  data: Hex
  kind:
    | "call"
    | "deny-signature"
    | "domain-signature"
    | "gas"
    | "grant-signature"
    | "rate-limit"
    | "timelock"
    | "timestamp"
}

export type SliceKernelPermissionData = {
  id: Hex
  policies: readonly SliceKernelPolicy[]
  signer: SliceKernelModularSignerData
  /**
   * A hook Kernel runs around each of the permission's executions, and the
   * data it is installed with after its id. A permission with one executes
   * only through `executeUserOp`.
   */
  hook?: { address: Address; data: Hex }
}

/**
 * A permission as one read of a chain shows it: Kernel's record of it, and
 * what Slice's WeightedSigner and TimelockPolicy keep for its id.
 * `signerConfiguration` and `timelock` are there only where Kernel holds
 * the permission and the module keeps a configuration for it. Kernel binds
 * no configuration to a permission id, so only these tell what a
 * permission at an id is.
 */
export type SliceKernelPermissionState = {
  /** Its scoped execution hook, where it has one. */
  hook?: Address
  installed: boolean
  policies: readonly Address[]
  signer: Address
  /** WeightedSigner's configuration hash: the keccak of its install data. */
  signerConfiguration?: Hex
  /** TimelockPolicy's configuration, and the EntryPoint it holds operations to. */
  timelock?: {
    delay: number
    entryPoint: Address
    expirationPeriod: number
    guardian: Address
  }
  /**
   * Whether no recovery module ever held the id for the account, so a
   * recovery can be installed at it: ScopedCallPolicy never did (it refuses
   * an id it held before, for good), and neither TimelockPolicy nor
   * WeightedSigner keeps a configuration for it.
   */
  unused: boolean
}

export type SliceKernelPermission = Omit<
  SliceKernelPermissionData,
  "signer"
> & {
  signer: SliceKernelModularSigner
}

/** A factory call that creates an account; empty once it is deployed. */
export type SliceKernelFactoryArgs = {
  factory?: Address | undefined
  factoryData?: Hex | undefined
}

export type SliceKernelAccount = SmartAccount<
  SmartAccountImplementation<
    Abi,
    "0.9",
    {
      /**
       * The KernelFactory call that creates the account, which ERC-6492
       * signatures and counterfactual proofs carry. `getFactoryArgs` is the
       * UserOperation's deployment, through Slice's Staker.
       */
      getCounterfactualFactoryArgs: () => Promise<SliceKernelFactoryArgs>
      initialPackages: readonly SliceKernelInstall[]
      permission?: SliceKernelPermission
      rootValidator: SliceKernelValidator
    }
  >
>

export type SliceKernelInstallTypedData = {
  domain: {
    /** Absent from an approval every chain accepts. */
    chainId?: number
    name: "Kernel"
    verifyingContract: Address
    version: "0.4.0"
  }
  message: {
    nonce: bigint
    packages: readonly SliceKernelInstall[]
  }
  primaryType: "InstallPackages"
  types: {
    Install: readonly [
      { name: "moduleType"; type: "uint256" },
      { name: "module"; type: "address" },
      { name: "moduleData"; type: "bytes" },
      { name: "internalData"; type: "bytes" }
    ]
    InstallPackages: readonly [
      { name: "nonce"; type: "uint256" },
      { name: "packages"; type: "Install[]" }
    ]
  }
}

export type SliceKernelSignUserOperation = (
  userOperation: UserOperation<"0.9"> & { chainId?: number }
) => Promise<Hex>
