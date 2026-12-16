import {
  type Address,
  concat,
  encodeAbiParameters,
  getContractAddress,
  type Hex,
  keccak256,
  pad,
  size,
  slice,
  toHex
} from "viem"
import { sliceWalletKernelAddresses } from "../constants"
import { sliceWalletKernelProxyInitCodeHash } from "../index"
import {
  resolveSliceWalletDeploymentProfile,
  sliceWalletCurrentDeploymentProfileId
} from "../kernel/deploymentProfiles"

type Install = {
  internalData: Hex
  module: Address
  moduleData: Hex
  moduleType: bigint | number
}

/**
 * The address KernelFactory gives an account created by the owner
 * `publicKey` (a passkey's key, then a leanSPHINCS key) with `packages`
 * after its root, worked out from the contracts' own rules rather than the
 * SDK's prediction: CREATE2 from the factory, salted with the keccak of the
 * index and each package's hash, the root's four first: the validator, its
 * `accountOwners` as a fallback run by DELEGATECALL and that fallback's
 * hook, none with data, then its owners under Kernel's own `initialize`. They
 * are the owner's one id at weight 1, threshold 1, under the zero salt: the low 20
 * bytes of keccak(CompositeKeyVerifier ‖ key), the key being
 * `threshold 2 ‖ count 2`, then the passkey's signer (P256KeyVerifier ‖ x ‖
 * y) and the leanSPHINCS key's (its verifier ‖ key), each after its 2-byte
 * length, with no salt.
 */
export const deriveTestAccountAddress = ({
  index,
  packages = [],
  publicKey
}: {
  index: bigint
  packages?: readonly Install[]
  publicKey: Hex
}) => {
  const verifiers = resolveSliceWalletDeploymentProfile(
    sliceWalletCurrentDeploymentProfileId
  ).addresses
  const member = (signer: Hex) => [toHex(size(signer), { size: 2 }), signer]
  const key = concat([
    "0x0202",
    ...member(concat([verifiers.p256KeyVerifier, slice(publicKey, 1, 65)])),
    ...member(concat([verifiers.leanSphincsAdapter, slice(publicKey, 65)]))
  ])
  const owners = encodeAbiParameters(
    [
      { type: "address[]" },
      { type: "uint24[]" },
      { type: "uint24" },
      { type: "bytes32" }
    ],
    [
      [slice(keccak256(concat([verifiers.compositeKeyVerifier, key])), 12)],
      [1],
      1,
      pad("0x00", { size: 32 })
    ]
  )
  const root = (
    [
      [1, "0x", "0x"],
      [3, "0x55a0ec85ff", "0x"],
      [11, "0x0355a0ec85", "0x"],
      [3, "0xba103dff00", owners]
    ] as const
  ).map(
    ([moduleType, internalData, moduleData]): Install => ({
      internalData,
      module: sliceWalletKernelAddresses.weightedValidator,
      moduleData,
      moduleType
    })
  )
  return getContractAddress({
    bytecodeHash: sliceWalletKernelProxyInitCodeHash,
    from: sliceWalletKernelAddresses.factory,
    opcode: "CREATE2",
    salt: keccak256(
      concat([
        toHex(index, { size: 32 }),
        ...[...root, ...packages].map((install) =>
          keccak256(
            concat([
              toHex(BigInt(install.moduleType), { size: 32 }),
              pad(install.module, { size: 32 }),
              keccak256(install.moduleData),
              keccak256(install.internalData)
            ])
          )
        )
      ])
    )
  })
}
