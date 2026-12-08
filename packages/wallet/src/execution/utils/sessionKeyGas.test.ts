import { describe, expect, test } from "bun:test"
import { custom, type Hex, toHex } from "viem"
import { sliceWalletOwnerVerifiers } from "../../protocol/ownerKey"
import {
  getSliceWalletAppGrantStubSignature,
  getSliceWalletAppGrantVerificationGas,
  getSliceWalletCosignedSessionStubSignature,
  getSliceWalletCosignedSessionVerificationGas
} from "../../protocol/sessionKey"
import { withSliceWalletSessionKeyGas } from "./sessionKeyGas"

const sliceWalletCosignedSessionStubSignature =
  getSliceWalletCosignedSessionStubSignature(
    sliceWalletOwnerVerifiers.leanSphincs
  )
const sliceWalletAppGrantStubSignature = getSliceWalletAppGrantStubSignature(
  sliceWalletOwnerVerifiers.leanSphincs
)
const sliceWalletCosignedSessionVerificationGas =
  getSliceWalletCosignedSessionVerificationGas(
    sliceWalletOwnerVerifiers.leanSphincs
  )
const sliceWalletAppGrantVerificationGas =
  getSliceWalletAppGrantVerificationGas(sliceWalletOwnerVerifiers.leanSphincs)

const estimate = {
  callGasLimit: "0x5208",
  preVerificationGas: "0xc350",
  verificationGasLimit: "0x186a0"
} as const

// The bundler's estimate with the stub, plus the check the stub skips.
const covered = toHex(100_000n + sliceWalletCosignedSessionVerificationGas)

const transport = withSliceWalletSessionKeyGas(
  custom({ request: async () => estimate })
)({})

const estimateWith = (
  signature: Hex,
  method = "eth_estimateUserOperationGas"
) =>
  transport.request({
    method,
    params: [
      { sender: "0x1000000000000000000000000000000000000001", signature }
    ]
  } as never)

describe("a co-signed key's gas estimate", () => {
  test("adds its leanSPHINCS check to the verification gas of an operation carrying its stub", async () => {
    await expect(
      estimateWith(sliceWalletCosignedSessionStubSignature)
    ).resolves.toEqual({ ...estimate, verificationGasLimit: covered })
    // Kernel prefixes the validator's signature: the stub inside still counts.
    await expect(
      estimateWith(`0x02${sliceWalletCosignedSessionStubSignature.slice(2)}`)
    ).resolves.toMatchObject({ verificationGasLimit: covered })
  })

  test("adds an app grant key's leanSPHINCS check to an operation carrying its stub", async () => {
    await expect(
      estimateWith(`0x02${sliceWalletAppGrantStubSignature.slice(2)}`)
    ).resolves.toEqual({
      ...estimate,
      verificationGasLimit: toHex(100_000n + sliceWalletAppGrantVerificationGas)
    })
  })

  test("leaves every other operation and request as the bundler answers", async () => {
    await expect(estimateWith(`0x${"ff".repeat(65)}`)).resolves.toEqual(
      estimate
    )
    await expect(
      estimateWith(
        sliceWalletCosignedSessionStubSignature,
        "eth_getUserOperationReceipt"
      )
    ).resolves.toEqual(estimate)
  })
})
