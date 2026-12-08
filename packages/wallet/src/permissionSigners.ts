import type { Address, Hex } from "viem"
import { toAccount } from "viem/accounts"
import {
  type SliceKernelModularSigner,
  sliceKernelCosignedSessionSignerAddress,
  sliceWalletAppGrantStubSignature,
  sliceWalletCosignedSessionStubSignature,
  sliceWalletKernelAddresses
} from "./protocol/index"
import {
  encodeSliceWalletAppGrantSignerData,
  encodeSliceWalletCosignedSessionSignerData
} from "./protocol/permission"

const toEmptySignerAccount = (address: Address) =>
  toAccount({
    address,
    async signMessage() {
      throw new Error("The Slice signer frame must provide this signature.")
    },
    async signTransaction() {
      throw new Error("A modular signer does not sign transactions.")
    },
    async signTypedData() {
      throw new Error("The Slice signer frame must provide this signature.")
    }
  })

export const toCosignedSessionSigner = ({
  coSignerAddress,
  publicKey,
  signerId
}: {
  coSignerAddress: Address
  publicKey: Hex
  signerId: Address
}): SliceKernelModularSigner => ({
  account: toEmptySignerAccount(signerId),
  address: sliceKernelCosignedSessionSignerAddress,
  data: encodeSliceWalletCosignedSessionSignerData({
    coSignerAddress,
    publicKey
  }),
  stubSignature: sliceWalletCosignedSessionStubSignature
})

/** An app grant's key: one leanSPHINCS key under WeightedSigner, signing alone. */
export const toSliceWalletAppGrantSigner = ({
  publicKey,
  signerId
}: {
  publicKey: Hex
  signerId: Address
}): SliceKernelModularSigner => ({
  account: toEmptySignerAccount(signerId),
  address: sliceWalletKernelAddresses.weightedSigner,
  data: encodeSliceWalletAppGrantSignerData(publicKey),
  stubSignature: sliceWalletAppGrantStubSignature
})
