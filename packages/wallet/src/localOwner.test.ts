import { expect, test } from "bun:test"
import { concat, type Hex, keccak256 } from "viem"
import {
  createSliceWalletRecoveryGuardians,
  deriveSliceWalletRecoveryBootstrap,
  encodeSliceWalletRootValidatorData,
  getSliceWalletLocalOwner,
  getSliceWalletOwnerId,
  getSliceWalletSignerId,
  parseSliceWalletAccountTarget,
  readSliceWalletOwnerKey,
  readSliceWalletRootInstallData,
  resolveSliceWalletRecoveryAccount,
  sliceWalletCurrentDeploymentProfileId,
  sliceWalletLeanSphincsCurrentVerifier
} from "./protocol/index"
import {
  encodeSliceWalletRecoveryCode,
  parseSliceWalletRecoveryCode
} from "./recoveryCode"
import { getSliceWalletRegistryProofChallenge } from "./registry"
import { getSliceWalletRelayCreation } from "./relay/scope"
import { createSliceWalletRootValidator } from "./rootValidator"
import { getSliceWalletAccountCreationGas } from "./rotation/estimate"

const passkey = {
  credentialIdHash: `0x${"22".repeat(32)}` as Hex,
  publicKey: `0x04${"33".repeat(64)}${"44".repeat(36)}` as Hex
}
const creationLocalSigner = concat([
  sliceWalletLeanSphincsCurrentVerifier,
  `0x${"66".repeat(36)}`
])
const credential = { ...passkey, creationLocalSigner }
const chainId = 8453
const recoveryGuardians = createSliceWalletRecoveryGuardians({
  keys: [
    { kind: "wallet", address: "0x0000000000000000000000000000000000000001" }
  ],
  threshold: 1
})
test("first-use operations budget the same second owner as relay deployment, only until deployed", () => {
  const ordinary = createSliceWalletRootValidator({
    chainId,
    credential: passkey
  })
  const paired = createSliceWalletRootValidator({ chainId, credential })
  expect(paired.getVerificationGas?.(null)).toBe(
    ordinary.getVerificationGas?.(null)
  )
  expect(paired.getVerificationGas?.([])).toBe(
    (ordinary.getVerificationGas?.([]) ?? 0n) +
      getSliceWalletAccountCreationGas(0, 2) -
      getSliceWalletAccountCreationGas(0)
  )
})
test("the registration assertion binds the second owner and the factory, replay and recovery agree", async () => {
  const registration = {
    accountIndex: 0,
    chainId,
    challenge: passkey.credentialIdHash,
    registrationKind: "initial" as const,
    recoveryGuardians
  }
  expect(
    getSliceWalletRegistryProofChallenge({
      ...registration,
      ...passkey,
      localOwnerKeys: [creationLocalSigner]
    })
  ).not.toBe(
    getSliceWalletRegistryProofChallenge({ ...registration, ...passkey })
  )
  const local = getSliceWalletLocalOwner(creationLocalSigner)
  const root = readSliceWalletRootInstallData(
    encodeSliceWalletRootValidatorData(credential)
  )
  expect(root?.owners.map((id) => id.toLowerCase()).sort()).toEqual(
    [
      getSliceWalletOwnerId(passkey.publicKey),
      getSliceWalletSignerId(creationLocalSigner)
    ]
      .map((id) => id.toLowerCase())
      .sort()
  )
  const { account } = await deriveSliceWalletRecoveryBootstrap({
    chainId,
    credential,
    recoveryGuardians
  })
  const row = {
    ...credential,
    accountIndex: 0,
    factoryVersion: sliceWalletCurrentDeploymentProfileId,
    recoveryGuardians
  }
  const creation = await getSliceWalletRelayCreation({
    account,
    chainId,
    credentials: [row]
  })
  expect(creation?.owners).toEqual([passkey, local])
  expect(
    await getSliceWalletRelayCreation({
      account,
      chainId,
      credentials: [{ ...row, creationLocalSigner: undefined }]
    })
  ).toBeNull()
  const code = encodeSliceWalletRecoveryCode({
    account,
    accountIndex: 0,
    chainId,
    creationLocalSigner,
    credentialIdHash: passkey.credentialIdHash,
    credentialPublicKey: passkey.publicKey,
    recoverySeed: keccak256(passkey.publicKey),
    recoveryGuardians
  })
  const result = parseSliceWalletRecoveryCode(code)
  expect(result.creationLocalSigner).toBe(
    creationLocalSigner.toLowerCase() as Hex
  )
  const recovered = await resolveSliceWalletRecoveryAccount({
    account,
    chainId,
    accountIndex: 0,
    credential: { ...passkey, creationLocalSigner: result.creationLocalSigner },
    recoveryGuardians
  })
  expect(recovered.account).toBe(account)
  const sibling = await resolveSliceWalletRecoveryAccount({
    account,
    chainId,
    accountIndex: 0,
    index: 7n,
    credential,
    recoveryGuardians
  })
  const expected = await deriveSliceWalletRecoveryBootstrap({
    chainId,
    index: 7n,
    credential: passkey,
    recoveryGuardians
  })
  expect(sibling.account).toBe(expected.account)
})
test("the target only accepts pinned standalone signers under their full hash and never as passkeys", () => {
  const owner = getSliceWalletLocalOwner(creationLocalSigner)
  const target = {
    account: "0x0000000000000000000000000000000000000001",
    version: 1,
    recovery: null,
    removed: [],
    owners: [passkey, owner]
  }
  expect(parseSliceWalletAccountTarget(target).owners).toHaveLength(2)
  expect(() =>
    parseSliceWalletAccountTarget({
      ...target,
      owners: [{ ...owner, credentialIdHash: passkey.credentialIdHash }]
    })
  ).toThrow()
  expect(() => getSliceWalletLocalOwner(`0x${"01".repeat(56)}`)).toThrow()
  expect(() =>
    getSliceWalletLocalOwner(
      concat([sliceWalletLeanSphincsCurrentVerifier, `0x${"00".repeat(36)}`])
    )
  ).toThrow()
  expect(() => readSliceWalletOwnerKey(creationLocalSigner)).toThrow()
})
