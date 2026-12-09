import { describe, expect, test } from "bun:test"
import { erc6492BootstrapFactoryAbi } from "@slicekit/abi/wallet"
import {
  decodeFunctionData,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex,
  serializeErc6492Signature
} from "viem"
import {
  kernelApprovedInstallAbi,
  kernelFactoryAbi
} from "./protocol/kernel/abi"
import { resolveSliceWalletDeploymentProfile } from "./protocol/kernel/deploymentProfiles"
import { sliceWalletLeanSphincsCurrentVerifier as verifier } from "./protocol/leanSphincs"
import { generateSliceWalletSessionKey } from "./protocol/sessionKey"
import { createSliceWalletServiceAccount } from "./serviceAccount"
import { parseSliceWalletSignInPermissionSignature } from "./signInPermission"
import {
  account,
  approval,
  audienceScopes,
  chainId,
  creation,
  grant,
  limits,
  passkey,
  signerFor
} from "./test/signInPermission"

const { addresses } = resolveSliceWalletDeploymentProfile()

describe("a sign-in permission's signature, read alone", () => {
  test("names the permission, its key and, before its install, the root's approval and its passkeys", async () => {
    const { key, signer } = await signerFor()
    const wrapped = await signer.signTypedData(grant)
    const bare = await signer.signTypedData(grant, { installed: true })
    const deploy = decodeFunctionData({
      abi: kernelFactoryAbi,
      data: creation.factoryData
    })
    expect(
      parseSliceWalletSignInPermissionSignature({ account, signature: wrapped })
    ).toEqual({
      install: {
        approval,
        creation: { index: deploy.args[1], packages: deploy.args[0] },
        passkeys: [passkey]
      },
      permissionId: signer.permission.id,
      signature: bare,
      signer: key.publicKey
    })
    expect(
      parseSliceWalletSignInPermissionSignature({ account, signature: bare })
    ).toEqual({
      install: null,
      permissionId: signer.permission.id,
      signature: bare,
      signer: key.publicKey
    })
  })

  test("is nothing for a preparation that is not exactly its install", async () => {
    const { preparation, signer } = await signerFor()
    const bare = await signer.signTypedData(grant, { installed: true })
    const [packages, index, call] = decodeFunctionData({
      abi: erc6492BootstrapFactoryAbi,
      data: preparation.data
    }).args as readonly [
      Parameters<typeof encodeFunctionData>[0]["args"],
      bigint,
      Hex
    ]
    const [, nonce, installs] = decodeFunctionData({
      abi: kernelApprovedInstallAbi,
      data: call
    }).args
    const withCall = (data: Hex) =>
      serializeErc6492Signature({
        address: preparation.address,
        data: encodeFunctionData({
          abi: erc6492BootstrapFactoryAbi,
          args: [packages as never, index, data],
          functionName: "deployAndCall"
        }),
        signature: bare
      })
    const install = (
      replayable: boolean,
      at: bigint,
      packagesInstalled: typeof installs
    ) =>
      encodeFunctionData({
        abi: kernelApprovedInstallAbi,
        args: [replayable, at, packagesInstalled, approval],
        functionName: "installModule"
      })
    const other = await signerFor()
    for (const signature of [
      // Replayable, at another key's nonce, or another key's permission.
      withCall(install(true, nonce, installs)),
      withCall(install(false, 0n, installs)),
      withCall(install(false, nonce, other.signer.permission.installs)),
      // Another account's creation, or another target.
      serializeErc6492Signature({
        address: preparation.address,
        data: encodeFunctionData({
          abi: erc6492BootstrapFactoryAbi,
          args: [packages as never, index + 1n, call],
          functionName: "deployAndCall"
        }),
        signature: bare
      }),
      serializeErc6492Signature({
        address: addresses.factory,
        data: preparation.data,
        signature: bare
      }),
      // Another key's wrapper around this key's signature.
      serializeErc6492Signature({ ...other.preparation, signature: bare })
    ])
      expect(
        parseSliceWalletSignInPermissionSignature({ account, signature })
      ).toBeNull()
  })

  test("is nothing for a root's grant signature or bytes that aren't one", async () => {
    const key = await generateSliceWalletSessionKey()
    const service = createSliceWalletServiceAccount({
      account,
      audienceScopes,
      chainId,
      limits,
      privateKey: key.privateKey,
      verifier
    })
    for (const signature of [
      await service.signTypedData(grant, { deployed: true }),
      "0x02",
      "0x1234",
      encodeAbiParameters([{ type: "bytes" }], ["0x02"]),
      42
    ])
      expect(
        parseSliceWalletSignInPermissionSignature({ account, signature })
      ).toBeNull()
  })
})
