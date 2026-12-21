import { erc6492BootstrapFactoryAbi } from "@slicekit/abi/wallet"
import {
  type Address,
  concat,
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
import { readSliceWalletCompositeKey } from "./compositeKey"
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
import { kernelTypedDataSignTailStart } from "./kernel/typedDataSign"
import { getSliceWalletLeanSphincsProfile } from "./leanSphincs"
import { readSliceWalletLocalOwnerKey } from "./localOwner"
import type { SliceKernelInstall } from "./types/kernel"
import {
  readSliceWalletApprovalSigner,
  splitSliceWalletWeightedApprovals
} from "./weightedApproval"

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
const createsAccount = (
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
  return createsAccount(account, creation) ? creation : null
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
    const wrapper = slice(given, 0, size(given) - 32)
    const [target, preparation, inner] = decodeAbiParameters(
      erc6492AbiParameters,
      wrapper
    )
    if (
      encodeAbiParameters(erc6492AbiParameters, [
        target,
        preparation,
        inner
      ]) !== wrapper ||
      endsWithErc6492Suffix(inner) ||
      !isRootSignature(inner)
    )
      return null
    const creation = readOnlyCreation(account, target, preparation)
    return creation === null ? null : { creation, signature: inner }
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
 * Registry mode includes local owners and distinguishes an unreadable
 * signature (null) from whole approvals naming no passkeys ([]).
 */
export function readSliceWalletRootSignaturePasskeys(
  signature: Hex,
  mode: "registry"
): Hex[] | null
export function readSliceWalletRootSignaturePasskeys(
  signature: Hex,
  includeLocal?: boolean
): Hex[]
export function readSliceWalletRootSignaturePasskeys(
  signature: Hex,
  mode: boolean | "registry" = false
): Hex[] | null {
  const unreadable = mode === "registry" ? null : []
  if (!isRootSignature(signature) || signature.length % 2 !== 0)
    return unreadable
  const keys = new Set<Hex>()
  const start = kernelTypedDataSignTailStart(signature)
  let whole = false
  // A personal signature can itself end in a plausible typed-data tail.
  for (const end of start === null
    ? [size(signature)]
    : [size(signature), start]) {
    if (end <= 1) continue
    let approvals: Hex[]
    try {
      approvals = splitSliceWalletWeightedApprovals(slice(signature, 1, end))
    } catch {
      continue
    }
    whole = true
    for (const approval of approvals) {
      if (slice(approval, 0, 1) === "0x00") continue
      try {
        addApprovalKeys(keys, approval, Boolean(mode))
      } catch {
        return unreadable
      }
    }
  }
  return whole ? [...keys] : unreadable
}

const addApprovalKeys = (
  keys: Set<Hex>,
  approval: Hex,
  includeLocal: boolean
) => {
  const signer = readSliceWalletApprovalSigner(approval)
  const pending = [signer]
  for (const member of pending) {
    if (size(member) === 20) continue
    const verifier = slice(member, 0, 20)
    if (isSliceWalletProfileContract("p256KeyVerifier", verifier)) {
      if (size(member) !== 84) throw new Error("Not a P-256 signer.")
      keys.add(concat(["0x04", slice(member, 20)]).toLowerCase() as Hex)
    } else if (isSliceWalletProfileContract("compositeKeyVerifier", verifier)) {
      pending.push(...readSliceWalletCompositeKey(slice(member, 20)).members)
    } else if (
      includeLocal &&
      member === signer &&
      getSliceWalletLeanSphincsProfile(verifier) &&
      readSliceWalletLocalOwnerKey(member)
    ) {
      keys.add(member.toLowerCase() as Hex)
    }
  }
}
