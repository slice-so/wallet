import { expect, test } from "bun:test"
import { numberToHex, zeroAddress } from "viem"
import { createSliceCheckoutPolicyDescriptor } from "./execution/commerce/policies"
import { encodeSliceWalletPermissionInstallCall } from "./permission"
import {
  createErc20TransferCallRule,
  createNativeTransferCallRule,
  createPermit2AllowanceCallRules,
  getWalletPermissionId
} from "./policy"
import {
  encodeSliceWalletSessionSigner,
  getSliceWalletSessionSignerId
} from "./sessionKey"
import type { WalletPolicyDescriptor } from "./types/policy"

// appPermission.test.ts checks the registry identity. permissionInstallCall.test.ts
// checks onboarding. These are the exact calls the two Kernel suites install.
const file = new URL(
  "../../../contracts/wallet/test/fixtures/appPermissions.json",
  import.meta.url
)
const account = "0x1000000000000000000000000000000000000001"
const recipient = "0x000000000000000000000000000000000000beef"
const spender = "0x00000000000000000000000000000000000a9900"
const token = "0x2000000000000000000000000000000000000002"
const chainId = 8453
const validAfter = 1_800_000_000
const validUntil = validAfter + 3_600
const grant = {
  account,
  chainId,
  feeLimit: { allowance: 410_000_000_000_000n, periodSec: 604_800 },
  grantKind: "generic",
  validAfter,
  validUntil,
  version: 1
} as const

function install(key: number, policy: WalletPolicyDescriptor) {
  const publicKey = encodeSliceWalletSessionSigner(
    numberToHex(key, { size: 40 })
  )
  const signerId = getSliceWalletSessionSignerId(publicKey)
  const id = getWalletPermissionId(policy, signerId)
  const call = encodeSliceWalletPermissionInstallCall({
    account,
    chainId,
    expiresAt: validUntil,
    grantKind: policy.grantKind,
    permissionId: id,
    policy,
    publicKey,
    signerId,
    ...(policy.grantKind === "checkout"
      ? {
          checkout: { allowanceUsdMicros: "100000000" },
          coSignerAddress: "0xe05fcC23807536bEe418f142D19fa0d21BB0cfF7" as const
        }
      : {})
  })
  if (call.to !== account || call.value !== 0n)
    throw new Error("Permission installation must be a zero-value self-call.")
  return { id, install: call.data }
}

const permissions = {
  checkout: install(
    1,
    createSliceCheckoutPolicyDescriptor({
      account,
      chainId,
      expiresAt: validUntil,
      startsAt: validAfter
    })
  ),
  transfer: install(2, {
    ...grant,
    calls: [createErc20TransferCallRule({ recipient, token })],
    spendingLimits: [{ allowance: 100n, periodSec: 86_400, token }]
  }),
  native: install(3, {
    ...grant,
    calls: [createNativeTransferCallRule({ recipient })],
    spendingLimits: [
      { allowance: 10n ** 16n, periodSec: 86_400, token: zeroAddress }
    ]
  }),
  permit2: install(4, {
    ...grant,
    calls: createPermit2AllowanceCallRules({ spender, token, validUntil }),
    feeLimit: { sponsor: "0x5555555555555555555555555555555555555555" },
    rateLimit: { count: 10, intervalSec: 60 },
    spendingLimits: [{ allowance: 200n, periodSec: 604_800, token }]
  })
}

if (import.meta.main && process.argv.includes("--write")) {
  await Bun.write(file, `${JSON.stringify(permissions, null, 2)}\n`)
} else {
  test("Kernel installs the SDK's current permission IDs and calldata", async () => {
    expect(await Bun.file(file).json()).toEqual(permissions)
  })
}
