import {
  bytesToHex,
  concat,
  type Hex,
  hexToBytes,
  keccak256,
  numberToHex,
  type TypedDataDefinition
} from "viem"
import { serializeKernelErc6492Signature } from "./kernel/erc6492Bootstrap"
import { toKernelTypedDataSign } from "./kernel/signatures"
import {
  kernelModuleType,
  kernelValidationType
} from "./protocol/kernel/constants"
import { resolveSliceWalletDeployment } from "./protocol/kernel/deploymentProfiles"
import {
  getKernelFactoryArgs,
  predictKernelAddress
} from "./protocol/kernel/factory"
import {
  encodeSliceWalletSessionSigner,
  signSliceWalletSessionKey
} from "./protocol/sessionKey"
import type { SliceWalletLeanSphincsOptions } from "./protocol/types/leanSphincs"
import { encodeSliceWalletKeyApproval } from "./protocol/weightedApproval"
import {
  encodeSliceWalletRootInstallData,
  encodeSliceWalletRootMessageApproval,
  sliceWalletRootCreationSalt
} from "./protocol/weightedRoot"

/*
 * A service account: the account a server signs as, one of Slice's Workers
 * or an app's own. Its root has one owner, a leanSPHINCS key
 * (`generateSliceWalletSessionKey`'s), at weight 1 under the threshold 1.
 * It is never deployed: it signs only messages, through ERC-1271, each
 * wrapped in ERC-6492 with the account's creation, which a verifier's
 * `eth_call` runs, so it never costs gas. An account not deployed answers
 * to its creation owner for good, so its key and that key's verifier fix it.
 */

const seedBytes = 32
const rootSignaturePrefix = numberToHex(kernelValidationType.root, { size: 1 })

/**
 * The service account of a leanSPHINCS key on `chainId`: its address, the
 * KernelFactory call that creates it, its root's install hash and the key's
 * signer.
 */
export const getSliceWalletServiceAccount = ({
  chainId,
  publicKey
}: {
  chainId: number
  /** The leanSPHINCS key, of the current deployment's verifier's size. */
  publicKey: Hex
}) => {
  const signer = encodeSliceWalletSessionSigner(publicKey)
  const deployment = resolveSliceWalletDeployment({ chainId })
  const moduleData = encodeSliceWalletRootInstallData({
    owners: [{ signer }],
    salt: sliceWalletRootCreationSalt
  })
  const packages = [
    {
      internalData: "0x",
      module: deployment.rootValidator,
      moduleData,
      moduleType: kernelModuleType.validator
    }
  ] as const
  return {
    account: predictKernelAddress({
      factory: deployment.factory,
      implementation: deployment.implementation,
      nonce: 0n,
      packages
    }),
    ...getKernelFactoryArgs({
      factory: deployment.factory,
      nonce: 0n,
      packages
    }),
    installHash: keccak256(moduleData),
    signer
  }
}

/**
 * The service account of a leanSPHINCS private key (its seed, then its key,
 * as `generateSliceWalletSessionKey` makes it) on `chainId`, and its
 * signature of typed data: Kernel's `TypedDataSign`, approved at the root by
 * the key, in ERC-6492 with the account's creation.
 */
export const createSliceWalletServiceAccount = ({
  chainId,
  leanSphincs,
  privateKey
}: {
  chainId: number
  leanSphincs?: SliceWalletLeanSphincsOptions
  privateKey: Uint8Array
}) => {
  const account = getSliceWalletServiceAccount({
    chainId,
    publicKey: bytesToHex(privateKey.subarray(seedBytes))
  })
  const deployment = resolveSliceWalletDeployment({ chainId })
  return {
    ...account,
    signTypedData: async (typedData: TypedDataDefinition): Promise<Hex> => {
      const { hash, tail } = toKernelTypedDataSign(
        typedData,
        account.account,
        chainId
      )
      const signature = await signSliceWalletSessionKey({
        ...(leanSphincs === undefined ? {} : { leanSphincs }),
        message: hexToBytes(
          encodeSliceWalletRootMessageApproval({
            hash,
            installHash: account.installHash,
            validator: deployment.rootValidator
          })
        ),
        privateKey
      })
      return serializeKernelErc6492Signature({
        ...(deployment.erc6492BootstrapFactory === undefined
          ? {}
          : { bootstrapFactory: deployment.erc6492BootstrapFactory }),
        factory: account.factory,
        factoryData: account.factoryData,
        kernelFactory: deployment.factory,
        signature: concat([
          rootSignaturePrefix,
          encodeSliceWalletKeyApproval({ signature, signer: account.signer }),
          tail
        ])
      })
    }
  }
}
