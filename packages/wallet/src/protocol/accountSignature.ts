import { erc6492BootstrapFactoryAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  decodeAbiParameters,
  decodeFunctionData,
  encodeAbiParameters,
  encodeFunctionData,
  getAbiItem,
  type Hex,
  isAddressEqual,
  isHex,
  numberToHex,
  size,
  slice,
  toFunctionSelector
} from "viem"
import { sliceWalletKernelAddresses } from "./constants"
import { kernelFactoryAbi } from "./kernel/abi"
import {
  compressKernelErc6492BootstrapCalldata,
  decompressKernelErc6492BootstrapCalldata
} from "./kernel/calldataCompression"
import { kernelValidationType } from "./kernel/constants"
import {
  isSliceWalletProfileContract,
  sliceWalletDeploymentProfiles
} from "./kernel/deploymentProfiles"
import { predictKernelAddress } from "./kernel/factory"
import { readKernelTypedDataSignTail } from "./kernel/typedDataSign"
import { readSliceWalletOwnerKey } from "./ownerKey"
import type { SliceKernelInstall } from "./types/kernel"
import { splitSliceWalletWeightedApprovals } from "./weightedApproval"
import {
  decodeSliceWalletPasskeyApproval,
  decodeSliceWalletRootApproval
} from "./weightedRoot"

/** ERC-6492: a signature that ends with these bytes carries a preparation. */
const erc6492Suffix =
  "0x6492649264926492649264926492649264926492649264926492649264926492" as const

const erc6492AbiParameters = [
  { name: "target", type: "address" },
  { name: "preparation", type: "bytes" },
  { name: "signature", type: "bytes" }
] as const

/** The first byte of a Kernel ERC-1271 signature the account's root checks. */
const rootSignatureType = numberToHex(kernelValidationType.root, { size: 1 })

const deployAndCallSelector = toFunctionSelector(
  getAbiItem({ abi: erc6492BootstrapFactoryAbi, name: "deployAndCall" })
)

type AccountCreation = {
  index: bigint
  packages: readonly SliceKernelInstall[]
}

const endsWithErc6492Suffix = (signature: Hex) =>
  size(signature) >= 32 && signature.endsWith(erc6492Suffix.slice(2))

/**
 * Each released profile's KernelFactory and Kernel implementation, once: an
 * account may have been created under any of them.
 */
const creationContracts = [
  ...new Map(
    sliceWalletDeploymentProfiles.map(
      ({ addresses: { factory, implementation } }) => [
        `${factory}${implementation}`.toLowerCase(),
        { factory, implementation }
      ]
    )
  ).values()
]

/**
 * Whether KernelFactory creates `account` from these packages at this index,
 * under a released profile's factory and implementation.
 */
export const createsSliceWalletAccount = (
  account: Address,
  { index, packages }: AccountCreation
) =>
  creationContracts.some((contracts) =>
    isAddressEqual(
      predictKernelAddress({ ...contracts, nonce: index, packages }),
      account
    )
  )

/** KernelFactory's `deploy` of `account`, in its one encoding, or null. */
const readCreation = (account: Address, call: Hex) => {
  const { args, functionName } = decodeFunctionData({
    abi: kernelFactoryAbi,
    data: call
  })
  if (
    functionName !== "deploy" ||
    encodeFunctionData({ abi: kernelFactoryAbi, args, functionName }) !== call
  )
    return null
  const creation = { index: args[1], packages: args[0] }
  return createsSliceWalletAccount(account, creation) ? creation : null
}

/**
 * The creation of `account` a wrapper's preparation only makes, as Slice
 * writes one: KernelFactory's `deploy`, or the same call compressed through
 * Slice's bootstrap factory. Null for any other preparation.
 */
const readOnlyCreation = (
  account: Address,
  target: Address,
  preparation: Hex
) => {
  if (isSliceWalletProfileContract("factory", target))
    return readCreation(account, preparation)
  if (
    !isAddressEqual(target, sliceWalletKernelAddresses.erc6492BootstrapFactory)
  )
    return null
  // Only the compressor's own output: one spelling for each call.
  const call = decompressKernelErc6492BootstrapCalldata(preparation)
  if (compressKernelErc6492BootstrapCalldata(call) !== preparation) return null
  return slice(call, 0, 4) !== deployAndCallSelector
    ? readCreation(account, call)
    : null
}

/**
 * An ERC-6492 wrapper's target, preparation and signature, each in its one
 * encoding, or null for a signature without the suffix or a wrapper inside
 * a wrapper (Kernel would open it too). It throws for bytes that don't
 * decode.
 */
export const readSliceWalletErc6492Wrapper = (signature: Hex) => {
  if (!endsWithErc6492Suffix(signature)) return null
  const wrapper = slice(signature, 0, size(signature) - 32)
  const [target, preparation, inner] = decodeAbiParameters(
    erc6492AbiParameters,
    wrapper
  )
  if (
    encodeAbiParameters(erc6492AbiParameters, [target, preparation, inner]) !==
      wrapper ||
    endsWithErc6492Suffix(inner)
  )
    return null
  return { preparation, signature: inner, target }
}

/** Whether a Kernel ERC-1271 signature asks for the account's root. */
const isRootSignature = (signature: Hex) =>
  size(signature) > 0 && slice(signature, 0, 1) === rootSignatureType

/**
 * A Slice account's root signature, read from the signature alone, for a
 * verifier that must know which passkeys it names before it asks a chain
 * (one that refuses a removed passkey, say). It reads no chain, and answers
 * the account's own signature (`0x00 ‖ …`), bare or out of an ERC-6492
 * wrapper whose preparation only creates the account: KernelFactory's
 * `deploy`, or the same call compressed through Slice's bootstrap factory.
 * Null for anything else, which a verifier refuses: a permission's
 * signature, a wrapper that does anything but create the account, a
 * wrapper inside a wrapper (Kernel would open it too).
 *
 * Every part is taken in its one encoding only, so a signature has one
 * reading here, the one Kernel and an ERC-6492 validator give it. The
 * answer says what the bytes are, not that the signature is valid: a
 * verifier checks it on the chain as before
 * (`readSliceWalletRootSignaturePasskeys` names its passkeys).
 */
export const parseSliceWalletAccountSignature = (
  parameters: Parameters<typeof readSliceWalletAccountSignature>[0]
): Hex | null => readSliceWalletAccountSignature(parameters)?.signature ?? null

/**
 * `parseSliceWalletAccountSignature`'s reading with the creation its
 * ERC-6492 wrapper carries: KernelFactory's packages and index, or null for
 * a bare signature. Null where that answers null.
 */
export const readSliceWalletAccountSignature = ({
  account,
  signature
}: {
  /** The account the signature is checked for. */
  account: Address
  /** The signature as it arrived. */
  signature?: unknown
}): { creation: AccountCreation | null; signature: Hex } | null => {
  if (
    typeof signature !== "string" ||
    !isHex(signature, { strict: true }) ||
    signature.length % 2 !== 0
  )
    return null
  try {
    const given = signature.toLowerCase() as Hex
    // 65 bytes is a key's own ECDSA signature, never Kernel's: a passkey's
    // approval alone is longer. Its first byte says nothing.
    if (size(given) === 65) return null
    if (!endsWithErc6492Suffix(given))
      return isRootSignature(given)
        ? { creation: null, signature: given }
        : null
    const wrapper = readSliceWalletErc6492Wrapper(given)
    if (wrapper === null || !isRootSignature(wrapper.signature)) return null
    const creation = readOnlyCreation(
      account,
      wrapper.target,
      wrapper.preparation
    )
    return creation === null ? null : { creation, signature: wrapper.signature }
  } catch {
    // Bytes that decode as none of the above name no passkey.
    return null
  }
}

/**
 * The passkeys a root signature's approvals name, as uncompressed P-256
 * keys (`0x04 ‖ x ‖ y`): a device's, from its composite approval, or a plain
 * passkey's, in
 * either layout Kernel takes for a message: with a `TypedDataSign` tail, or
 * without one (`PersonalSign`). `signature` is the account's own, out of any
 * ERC-6492 wrapper (`parseSliceWalletAccountSignature`).
 *
 * It checks nothing: a key named here is only one the account's root would
 * check, so a verifier can refuse a passkey it knows was removed before the
 * chain answers. Empty for anything else.
 */
export const readSliceWalletRootSignaturePasskeys = (signature: Hex): Hex[] => {
  const keys = new Set<Hex>()
  const tail = readKernelTypedDataSignTail(signature)
  for (const candidate of tail === null
    ? [signature]
    : [signature, tail.signature]) {
    if (size(candidate) < 2 || slice(candidate, 0, 1) !== rootSignatureType)
      continue
    for (const passkey of readSliceWalletRootApprovalPasskeys(
      slice(candidate, 1)
    ))
      keys.add(passkey)
  }
  return [...keys]
}

/**
 * The passkeys the root's approvals name (the bytes after a root
 * signature's type, or the approval Kernel's `installModule` takes), as
 * `readSliceWalletRootSignaturePasskeys` reads them. Empty for anything else.
 */
export const readSliceWalletRootApprovalPasskeys = (approvals: Hex): Hex[] => {
  let split: Hex[]
  try {
    split = splitSliceWalletWeightedApprovals(approvals)
  } catch {
    return []
  }
  const keys = new Set<Hex>()
  for (const approval of split) {
    const passkey = readApprovalPasskey(approval)
    if (passkey !== null) keys.add(passkey.toLowerCase() as Hex)
  }
  return [...keys]
}

/** The passkey an approval names: a device's or a plain passkey's, or none. */
const readApprovalPasskey = (approval: Hex): Hex | null => {
  try {
    return readSliceWalletOwnerKey(
      decodeSliceWalletRootApproval(approval).publicKey
    ).passkey
  } catch {
    // Not a device's approval.
  }
  try {
    return decodeSliceWalletPasskeyApproval(approval).publicKey
  } catch {
    // Another kind of key: no passkey of the account.
    return null
  }
}
