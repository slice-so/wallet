import { cosignedSessionSignerAbi } from "@slicekit/abi/wallet"
import { type Address, type Hex, isAddressEqual, pad } from "viem"

export const cosignedSessionConfiguration = (
  signer: Address,
  permissionId: Hex,
  account: Address
) =>
  ({
    abi: cosignedSessionSignerAbi,
    address: signer,
    args: [pad(permissionId, { dir: "right", size: 32 }), account],
    functionName: "configuration"
  }) as const

export const matchesCosignedSession = (
  [signerId, coSigner, initialized]: readonly [Address, Address, boolean],
  expectedSignerId: Address,
  expectedCoSigner: Address
) =>
  initialized &&
  isAddressEqual(signerId, expectedSignerId) &&
  isAddressEqual(coSigner, expectedCoSigner)
