import { describe, expect, test } from "bun:test"
import {
  concat,
  getAddress,
  type Hex,
  hashTypedData,
  keccak256,
  parseErc6492Signature,
  size,
  slice,
  toHex,
  zeroAddress,
  zeroHash
} from "viem"
import { applySliceWalletAccountTargetChange } from "./accountTargetCalls"
import {
  assertSliceWalletRootCredentialControlsAccount,
  readSliceWalletRootSignatureKey,
  verifySliceWalletRootSignature
} from "./protocol/authorization"
import {
  encodeSliceWalletRootValidatorData,
  generateSliceWalletLocalOwner,
  getSliceWalletOwnerId,
  getSliceWalletRecoveryGuardianSigner,
  getSliceWalletRootInstallHash,
  isSliceWalletOwnerKeyUnder,
  parseSliceWalletAccountTarget,
  predictSliceWalletKernelAccountAddress,
  readSliceWalletKeyApproval,
  readSliceWalletRootInstallData,
  resolveSliceWalletRecoveryAccount,
  signSliceWalletLocalOwnerApproval,
  sliceWalletOwnerVerifiers,
  sliceWalletRootCreationSalt,
  verifySliceWalletAccountTargetProof,
  verifySliceWalletRootApproval
} from "./protocol/index"
import { sliceWalletCurrentDeploymentProfileId } from "./protocol/kernel"
import { getSliceWalletRelayCreation } from "./relay/scope"
import {
  createSliceWalletLocalRootSigner,
  createSliceWalletRegisteredKernelAccount
} from "./rootValidator"
import {
  getSliceWalletAccountChangeApproval,
  getSliceWalletAccountChangeProof,
  prepareSliceWalletAccountChange,
  signSliceWalletAccountChange
} from "./rotation/change"
import {
  getSliceWalletAccountCreation,
  getSliceWalletRegistryAccountCreation
} from "./rotation/creation"
import {
  recovery,
  recoveryGuardians
} from "./rotation/test/accountChangeFixtures"
import {
  chainId,
  credentialOf,
  first,
  idOrigin,
  phone
} from "./rotation/test/accountTargetWorld"
import { createRootChain } from "./test/rootChain"

const createLocal = async () => {
  let saved = new Uint8Array()
  let scratch = new Uint8Array()
  const credential = await generateSliceWalletLocalOwner({
    saveSeed: async (bytes) => {
      scratch = bytes
      saved = bytes.slice()
    }
  })
  return { credential, readSeed: async () => saved.slice(), scratch }
}

const passkey = credentialOf(first)

describe("a local owner", () => {
  test("does not return an owner if storage failed, and wipes the seed", async () => {
    let scratch = new Uint8Array()
    await expect(
      generateSliceWalletLocalOwner({
        saveSeed: async (bytes) => {
          scratch = bytes
          throw new Error("storage failed")
        }
      })
    ).rejects.toThrow("storage failed")
    expect(scratch).toEqual(new Uint8Array(32))
  })

  test("signs only the requested root hash and clears temporary seeds, including on failure", async () => {
    const { credential, scratch, readSeed } = await createLocal()
    const { publicKey, credentialIdHash } = credential
    expect(scratch).toEqual(new Uint8Array(32))
    expect(credentialIdHash).toBe(keccak256(publicKey))
    expect(getSliceWalletOwnerId(publicKey)).toBe(
      getAddress(slice(credentialIdHash, 12))
    )
    const hash = keccak256(toHex("root approval"))
    const temporary = await readSeed()
    const approval = await signSliceWalletLocalOwnerApproval({
      hash,
      publicKey,
      readSeed: async () => temporary
    })
    expect(temporary).toEqual(new Uint8Array(32))
    expect(readSliceWalletKeyApproval(approval).signer).toBe(publicKey)
    const input = { approval, hash, idOrigin, publicKey }
    expect(await verifySliceWalletRootApproval(input)).toBe(true)
    expect(
      await verifySliceWalletRootApproval({ ...input, hash: zeroHash })
    ).toBe(false)
    expect(
      await verifySliceWalletRootApproval({
        ...input,
        publicKey: passkey.publicKey
      })
    ).toBe(false)
    const other = await createLocal()
    const wrong = await other.readSeed()
    await expect(
      signSliceWalletLocalOwnerApproval({
        hash,
        publicKey,
        readSeed: async () => wrong
      })
    ).rejects.toThrow()
    expect(wrong).toEqual(new Uint8Array(32))
  })

  test("binds a local credential to a known verifier and its full key", async () => {
    const { credential } = await createLocal()
    expect(
      isSliceWalletOwnerKeyUnder(
        credential.publicKey,
        sliceWalletOwnerVerifiers
      )
    ).toBe(true)
    expect(() =>
      getSliceWalletRecoveryGuardianSigner({
        kind: "passkey",
        publicKey: credential.publicKey
      })
    ).toThrow()
    const data = (publicKey: Hex) =>
      encodeSliceWalletRootValidatorData([
        { credentialIdHash: keccak256(publicKey), publicKey }
      ])
    for (const key of [
      concat([zeroAddress, slice(credential.publicKey, 20)]),
      slice(credential.publicKey, 0, size(credential.publicKey) - 1),
      concat([slice(credential.publicKey, 0, 20), `0x${"00".repeat(36)}`])
    ])
      expect(() => data(key)).toThrow()
    expect(() =>
      encodeSliceWalletRootValidatorData([
        { ...credential, credentialIdHash: zeroHash }
      ])
    ).toThrow()
    expect(() =>
      encodeSliceWalletRootValidatorData([passkey, credential, passkey])
    ).toThrow()
    expect(() => encodeSliceWalletRootValidatorData([])).toThrow()
    expect(encodeSliceWalletRootValidatorData([passkey])).toBe(
      encodeSliceWalletRootValidatorData(passkey)
    )
  })

  test("reconstructs the same creation with recovery from all initial owners in either order", async () => {
    const { credential } = await createLocal()
    for (const owners of [[credential], [passkey, credential]]) {
      const account = await predictSliceWalletKernelAccountAddress({
        chainId,
        owners,
        recoveryGuardians
      })
      const { client } = createRootChain({
        account,
        state: { deployed: false, owners: [] }
      })
      const initConfig = recovery.initConfig
      const reversed = [...owners].reverse()
      const call = getSliceWalletAccountCreation({
        account,
        chainId,
        owners: reversed,
        index: 0n,
        initConfig
      })
      const wallet = await createSliceWalletRegisteredKernelAccount({
        chainId,
        client,
        owners,
        initConfig
      })
      expect(wallet.address).toBe(account)
      expect(await wallet.getCounterfactualFactoryArgs()).toEqual({
        factory: call.factory,
        factoryData: call.factoryData
      })
      const restored = await resolveSliceWalletRecoveryAccount({
        chainId,
        owners: reversed,
        recoveryGuardians,
        account,
        accountIndex: 0
      })
      expect(restored).toMatchObject({ account, initConfig })
      const metadata = {
        factoryVersion: sliceWalletCurrentDeploymentProfileId,
        accountIndex: 0,
        recoveryGuardians
      }
      const credentials = reversed.map((owner) => ({
        ...owner,
        ...metadata,
        registrationKind: "initial" as const
      }))
      const added = {
        ...metadata,
        ...credentialOf(phone),
        registrationKind: "added" as const
      }
      const args = { account, chainId, credentials: [added, ...credentials] }
      expect(await getSliceWalletRegistryAccountCreation(args)).toEqual(call)
      if (owners.length > 1) {
        const [owner] = credentials
        if (!owner) throw new Error("Missing creation owner.")
        expect(
          await getSliceWalletRegistryAccountCreation({
            ...args,
            credentials: [{ ...owner, creationOwners: owners }]
          })
        ).toEqual(call)
      }
      const relay = await getSliceWalletRelayCreation(args)
      expect(relay?.call).toEqual(call)
      expect(relay?.recovery).toEqual({
        permissionId: recovery.permissionId,
        recoveryGuardians
      })
      expect(relay?.owners).toHaveLength(owners.length)
      for (const owner of owners) expect(relay?.owners).toContainEqual(owner)
      expect(
        await getSliceWalletRelayCreation({
          ...args,
          credentials: [added, ...credentials.slice(1)]
        })
      ).toBeNull()
      expect(
        await getSliceWalletRelayCreation({
          ...args,
          credentials: credentials.map((row) => ({
            ...row,
            registrationKind: "added"
          }))
        })
      ).toBeNull()
      expect(
        await getSliceWalletRelayCreation({
          ...args,
          credentials: credentials.map((row) =>
            row === credentials.at(-1)
              ? { ...row, recoveryGuardians: null }
              : row
          )
        })
      ).toBeNull()
      const installed = readSliceWalletRootInstallData(
        encodeSliceWalletRootValidatorData(owners)
      )
      expect(installed?.owners).toEqual(
        owners
          .map(({ publicKey }) => getSliceWalletOwnerId(publicKey))
          .sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()))
      )
    }
  })

  test("binds a local typed-data signature to the whole undeployed root and the signing owner", async () => {
    const { credential, readSeed } = await createLocal()
    const owners = [passkey, credential]
    const { account, factory, factoryData } = getSliceWalletAccountCreation({
      chainId,
      owners,
      index: 0n
    })
    const { client } = createRootChain({
      account,
      state: { deployed: false, owners: [] }
    })
    const input = {
      account,
      accountIndex: 0,
      chainId,
      client,
      credential,
      accountFactory: factory,
      accountFactoryData: factoryData
    }
    const root = await assertSliceWalletRootCredentialControlsAccount(input)
    expect(root.installHash).toBe(
      keccak256(encodeSliceWalletRootValidatorData(owners))
    )
    await expect(
      assertSliceWalletRootCredentialControlsAccount({
        ...input,
        credential: { ...credential, credentialIdHash: zeroHash }
      })
    ).rejects.toThrow()
    await expect(
      assertSliceWalletRootCredentialControlsAccount({
        ...input,
        credential: (await createLocal()).credential
      })
    ).rejects.toThrow()
    const wallet = await createSliceWalletRegisteredKernelAccount({
      chainId,
      client,
      owners,
      rootSigner: createSliceWalletLocalRootSigner({
        chainId,
        client,
        publicKey: credential.publicKey,
        readSeed
      })
    })
    const data = {
      domain: { chainId, name: "Local owner", verifyingContract: account },
      types: { Note: [{ name: "value", type: "uint256" }] },
      primaryType: "Note",
      message: { value: 42n }
    } as const
    const { signature } = parseErc6492Signature(
      await wallet.signTypedData(data)
    )
    const signed = {
      account,
      chainId,
      hash: hashTypedData(data),
      idOrigin,
      publicKey: credential.publicKey,
      signature,
      ...root
    }
    expect(await verifySliceWalletRootSignature(signed)).toBe(true)
    expect(
      readSliceWalletRootSignatureKey({ ...signed, includeLocal: true })
    ).toBe(credential.publicKey.toLowerCase() as Hex)
    expect(
      await verifySliceWalletRootSignature({
        ...signed,
        installHash: keccak256(encodeSliceWalletRootValidatorData(credential))
      })
    ).toBe(false)
  })

  test("an added local owner signs a change that removes the passkey and cannot be relabelled", async () => {
    const { credential, readSeed } = await createLocal()
    const creation = getSliceWalletAccountCreation({
      chainId,
      credential: passkey,
      index: 0n
    })
    const { account } = creation
    const initial = { owners: [passkey], recovery: null }
    const current = applySliceWalletAccountTargetChange({
      account,
      creation: initial,
      current: null,
      change: { kind: "add", owner: credential }
    })
    expect(current.owners).toContainEqual(credential)
    expect(() =>
      parseSliceWalletAccountTarget({
        ...current,
        owners: [{ ...credential, credentialIdHash: zeroHash }]
      })
    ).toThrow()
    const target = applySliceWalletAccountTargetChange({
      account,
      creation: initial,
      current,
      change: { kind: "remove", passkey }
    })
    expect(target.owners).toEqual([credential])
    const { copy } = prepareSliceWalletAccountChange({
      chains: [],
      creation: { ...initial, call: creation },
      previous: current,
      signer: credential,
      target
    })
    const operations = [{ chainId: null, userOperation: copy }]
    const installHash = getSliceWalletRootInstallHash({
      ...initial,
      salt: sliceWalletRootCreationSalt
    })
    const approval = getSliceWalletAccountChangeApproval({
      installHash,
      operations
    })
    const [signed] = signSliceWalletAccountChange({
      ...approval,
      operations,
      approval: await signSliceWalletLocalOwnerApproval({
        hash: approval.hash,
        publicKey: credential.publicKey,
        readSeed
      })
    })
    if (!signed) throw new Error("Missing copy.")
    const proof = getSliceWalletAccountChangeProof({
      copy: signed.userOperation,
      installHash,
      signer: credential
    })
    expect(
      await verifySliceWalletAccountTargetProof({ idOrigin, proof, target })
    ).toBe(true)
    expect(
      await verifySliceWalletAccountTargetProof({
        idOrigin,
        proof: {
          ...proof,
          signer: { ...proof.signer, credentialIdHash: zeroHash }
        },
        target
      })
    ).toBe(false)
  })
})
