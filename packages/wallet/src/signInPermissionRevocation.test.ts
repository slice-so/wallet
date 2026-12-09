import { describe, expect, test } from "bun:test"
import {
  decodeFunctionData,
  encodeAbiParameters,
  encodeFunctionData,
  type Hex
} from "viem"
import { kernelValidationManagementAbi } from "./protocol/kernel/abi"
import { generateSliceWalletSessionKey } from "./protocol/sessionKey"
import type { SliceKernelClient } from "./protocol/types/kernel"
import {
  buildSliceWalletSignInPermissionRevocationCalls,
  getSliceWalletSignInPermission
} from "./signInPermission"

const account = "0x2222222222222222222222222222222222222222" as const

const permissionOf = async () =>
  getSliceWalletSignInPermission({
    audienceScopes: [
      { audience: "https://api.app.example", scopes: ["orders:write"] }
    ],
    limits: {
      maxRemainingDelegations: 0,
      maxRequestValiditySeconds: 60,
      maxSessionSeconds: 7 * 86_400
    },
    signer: (await generateSliceWalletSessionKey()).publicKey,
    validUntil: 1_800_000_000 + 30 * 86_400
  })

/** The account's state: its code, the key's nonce and the modules. */
const accountState = ({
  code = "0x01",
  installed,
  nonce
}: {
  code?: Hex
  installed: boolean
  nonce: bigint
}) => {
  const asked: unknown[][] = []
  const client = {
    getCode: async () => code,
    multicall: async ({
      contracts
    }: {
      contracts: readonly { args: unknown[] }[]
    }) => {
      asked.push(contracts.map(({ args }) => args))
      return [nonce, ...contracts.slice(1).map(() => installed)]
    }
  } as unknown as SliceKernelClient
  return { asked, client }
}

describe("revoking a sign-in permission", () => {
  test("burns its install nonce key while it isn't installed, voiding the root's approval", async () => {
    const permission = await permissionOf()
    const key = permission.installNonce >> 64n
    const { asked, client } = accountState({
      installed: false,
      nonce: permission.installNonce
    })
    const calls = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client,
      permission
    })
    // One read of the key's nonce and the permission's modules.
    expect(asked).toHaveLength(1)
    expect(asked[0]?.[0]).toEqual([key])
    expect(calls).toEqual([
      {
        data: encodeFunctionData({
          abi: kernelValidationManagementAbi,
          args: [key, 1n],
          functionName: "setNonce"
        }),
        to: account,
        value: 0n
      }
    ])
    // Past a sequence already burned, the next one.
    const burned = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client: accountState({
        installed: false,
        nonce: permission.installNonce + 4n
      }).client,
      permission
    })
    expect(
      decodeFunctionData({
        abi: kernelValidationManagementAbi,
        data: burned[0]?.data ?? "0x"
      }).args
    ).toEqual([key, 5n])
    // An account without code takes the first one in its deployment.
    const undeployed = accountState({
      code: "0x",
      installed: false,
      nonce: 0n
    })
    expect(
      await buildSliceWalletSignInPermissionRevocationCalls({
        account,
        client: undeployed.client,
        permission
      })
    ).toEqual(calls)
    expect(undeployed.asked).toEqual([])
  })

  test("uninstalls it once installed: its policy, then its signer", async () => {
    const permission = await permissionOf()
    const calls = await buildSliceWalletSignInPermissionRevocationCalls({
      account,
      client: accountState({
        installed: true,
        nonce: permission.installNonce + 1n
      }).client,
      permission
    })
    expect(
      calls.map(({ data }) =>
        decodeFunctionData({ abi: kernelValidationManagementAbi, data })
      )
    ).toEqual(
      permission.installs.map((install) => ({
        args: [
          install.moduleType,
          install.module,
          encodeAbiParameters(
            [{ type: "bytes" }, { type: "bytes" }],
            [install.moduleData, install.internalData]
          )
        ],
        functionName: "uninstallModule"
      }))
    )
    expect(calls.every(({ to, value }) => to === account && value === 0n)).toBe(
      true
    )
  })
})
