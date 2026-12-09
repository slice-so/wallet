import { describe, expect, spyOn, test } from "bun:test"
import * as chains from "../chains"
import { withUndeployedSliceFactories } from "../test/undeployedSliceFactories"
import {
  getSliceWalletChainProfiles,
  getSliceWalletCreationProfiles,
  getSliceWalletKeyProfiles,
  resolveSliceWalletDeployment,
  resolveSliceWalletDeploymentProfile,
  resolveSliceWalletKeyProfile,
  resolveSliceWalletRootProfile,
  sliceWalletCurrentDeploymentProfileId,
  sliceWalletDeploymentProfiles,
  sliceWalletKernelV4Ep09R1DeploymentProfileId,
  sliceWalletKernelV4Ep09RehearsalDeploymentProfileId,
  sliceWalletRootValidators
} from "./deploymentProfiles"

describe("Slice Wallet deployment profiles", () => {
  test("resolves only the exact immutable r1 id", () => {
    expect(
      resolveSliceWalletDeploymentProfile(
        sliceWalletKernelV4Ep09R1DeploymentProfileId
      ).id
    ).toBe(sliceWalletKernelV4Ep09R1DeploymentProfileId)
    for (const selector of [
      "0.4.0",
      "Kernel 0.4.0",
      "4.0",
      "kernel 0.4.0",
      " 0.4.0",
      "0.4.1"
    ]) {
      expect(() => resolveSliceWalletDeploymentProfile(selector)).toThrow(
        "Unknown Slice Wallet deployment profile"
      )
    }
  })

  test("gives an explicit persisted selector precedence over the default", () => {
    expect(
      resolveSliceWalletDeploymentProfile(
        sliceWalletKernelV4Ep09R1DeploymentProfileId,
        "future-default"
      ).id
    ).toBe(sliceWalletKernelV4Ep09R1DeploymentProfileId)
    expect(() =>
      resolveSliceWalletDeploymentProfile(undefined, "future-default")
    ).toThrow("Unknown Slice Wallet deployment profile")
  })

  test("names, until it is released, the addresses the manifest records", () => {
    const { addresses } = resolveSliceWalletDeploymentProfile(
      sliceWalletCurrentDeploymentProfileId
    )
    const { contracts } = resolveSliceWalletDeployment({
      chainId: 8453
    }).manifest
    expect(addresses).toEqual({
      compositeKeyVerifier: contracts.compositeKeyVerifier.address,
      factory: contracts.kernelFactory.address,
      grantSignaturePolicy: contracts.grantSignaturePolicy.address,
      implementation: contracts.kernelImplementation.address,
      leanSphincsVerifier: contracts.leanSphincsVerifier.address,
      p256KeyVerifier: contracts.p256KeyVerifier.address,
      parentExecutor: contracts.parentExecutor.address,
      rootValidator: contracts.weightedValidator.address,
      scopedCallPolicy: contracts.scopedCallPolicy.address,
      timelockPolicy: contracts.timelockPolicy.address,
      weightedSigner: contracts.weightedSigner.address
    })
    expect(Object.isFrozen(addresses)).toBe(true)
  })

  // Every account of a released profile depends on its addresses: none may
  // change, and code that acts for an existing account must read its root
  // and recovery modules from its own profile before a profile with others
  // is added (plans/slice-id/plan_P1_slice-id-post-quantum.md, "Accounts
  // outlive deployments"). Verifiers may differ: an owner's key names its own.
  test("changes only the verifiers new owners name until accounts resolve their own", () => {
    const sets = new Set(
      sliceWalletDeploymentProfiles.map(
        ({
          addresses: {
            compositeKeyVerifier: _composite,
            leanSphincsVerifier: _leanSphincs,
            p256KeyVerifier: _passkey,
            ...rest
          }
        }) => JSON.stringify(rest)
      )
    )
    expect(sets.size).toBe(1)
  })

  test("resolves the stand-in for the Foundation's leanSPHINCS verifier on development chains alone", () => {
    const profile = resolveSliceWalletDeploymentProfile(
      sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
    )
    const r1 = resolveSliceWalletDeploymentProfile(
      sliceWalletKernelV4Ep09R1DeploymentProfileId
    )
    expect(profile.addresses).toEqual({
      ...r1.addresses,
      leanSphincsVerifier: resolveSliceWalletDeployment({ chainId: 31337 })
        .manifest.contracts.leanSphincsRehearsalVerifier.address
    })
    expect(profile.addresses.leanSphincsVerifier).not.toBe(
      r1.addresses.leanSphincsVerifier
    )
    const development = resolveSliceWalletDeployment({
      chainId: 31337,
      factoryVersion: profile.id
    })
    expect(development.profile.id).toBe(profile.id)
    expect(development.factory).toBe(r1.addresses.factory)
    expect(development.rootValidator).toBe(r1.addresses.rootValidator)
    for (const chainId of [1, 10, 8453, 42161])
      expect(() =>
        resolveSliceWalletDeployment({ chainId, factoryVersion: profile.id })
      ).toThrow("is not provisioned on chain")
  })

  test("freezes r1 and resolves its chain facts through the manifest", () => {
    const profile = sliceWalletDeploymentProfiles[0]
    expect(sliceWalletCurrentDeploymentProfileId).toBe(profile.id)
    expect(Object.isFrozen(sliceWalletDeploymentProfiles)).toBe(true)
    expect(Object.isFrozen(profile)).toBe(true)
    expect(Object.isFrozen(profile.contractKeys)).toBe(true)

    const deployment = resolveSliceWalletDeployment({
      chainId: 8453,
      factoryVersion: sliceWalletKernelV4Ep09R1DeploymentProfileId
    })
    expect(deployment.factory).toBe(
      deployment.manifest.contracts.kernelFactory.address
    )
    expect(deployment.implementation).toBe(
      deployment.manifest.contracts.kernelImplementation.address
    )
    expect(deployment.rootValidator).toBe(
      deployment.manifest.contracts.weightedValidator.address
    )
    expect(deployment.entryPoint.address).toBe(
      deployment.manifest.contracts.entryPoint.address
    )
    // Slice's Staker on Base, and its bootstrap factory once Base's record
    // holds that factory's runtime.
    expect(deployment.erc6492BootstrapFactory).toBe(
      deployment.manifest.contracts.erc6492BootstrapFactory.runtimeCodeHash ===
        null
        ? undefined
        : "0x44c4910510C26E84670478d3538eCc1a810C3B7b"
    )
    expect(deployment.staker).toBe("0x6A050D4D492735F8CDec62fdB118FDbeA59daAff")

    const developmentDeployment = resolveSliceWalletDeployment({
      chainId: 31337
    })
    expect(developmentDeployment.erc6492BootstrapFactory).toBe(
      developmentDeployment.manifest.contracts.erc6492BootstrapFactory.address
    )
    expect(developmentDeployment.staker).toBe(
      developmentDeployment.manifest.contracts.sliceStaker.address
    )
    expect(developmentDeployment.staker).not.toBeNull()
  })

  test("counts a recorded address as no deployment until its runtime is recorded", async () => {
    await withUndeployedSliceFactories(8453, () => {
      const deployment = resolveSliceWalletDeployment({ chainId: 8453 })
      expect(deployment.manifest.contracts.sliceStaker.address).toBe(
        "0x6A050D4D492735F8CDec62fdB118FDbeA59daAff"
      )
      expect(
        deployment.manifest.contracts.erc6492BootstrapFactory.address
      ).toBe("0x44c4910510C26E84670478d3538eCc1a810C3B7b")
      expect(deployment.erc6492BootstrapFactory).toBeUndefined()
      expect(deployment.staker).toBeNull()
    })
    // Development chains count their recorded addresses: seeding deploys
    // them, and Anvil's Staker has no recorded runtime.
    const development = resolveSliceWalletDeployment({ chainId: 31337 })
    expect(
      development.manifest.contracts.sliceStaker.runtimeCodeHash
    ).toBeNull()
    expect(development.staker).toBe(
      "0x9D5Bf6104639B9B7Ea2a36e244b64C2C2b92a929"
    )
  })
})

describe("an account's own profile", () => {
  const r1 = resolveSliceWalletDeploymentProfile(
    sliceWalletKernelV4Ep09R1DeploymentProfileId
  )
  const rehearsal = resolveSliceWalletDeploymentProfile(
    sliceWalletKernelV4Ep09RehearsalDeploymentProfileId
  )
  const ids = (profiles: readonly { id: string }[]) =>
    profiles.map(({ id }) => id)
  const stranger = "0x0000000000000000000000000000000000000002" as const

  test("lists every released root once", () => {
    expect(sliceWalletRootValidators).toEqual([r1.addresses.rootValidator])
    expect(Object.isFrozen(sliceWalletRootValidators)).toBe(true)
  })

  // Profiles that share a root are told apart by what later keys name, so
  // either answers an account's root and recovery.
  test("profiles that share a root share its recovery modules", () => {
    for (const left of sliceWalletDeploymentProfiles)
      for (const right of sliceWalletDeploymentProfiles)
        if (left.addresses.rootValidator === right.addresses.rootValidator)
          for (const module of [
            "scopedCallPolicy",
            "timelockPolicy",
            "weightedSigner"
          ] as const)
            expect(left.addresses[module]).toBe(right.addresses[module])
  })

  test("lists the profiles a chain runs, oldest first", () => {
    expect(ids(getSliceWalletChainProfiles(31337))).toEqual([
      r1.id,
      rehearsal.id
    ])
    expect(ids(getSliceWalletChainProfiles(8453))).toEqual([r1.id])
  })

  test("reads a creation's profiles from its factory and root, the recorded one first", () => {
    const creation = {
      factory: r1.addresses.factory,
      rootValidator: r1.addresses.rootValidator
    }
    expect(
      ids(getSliceWalletCreationProfiles({ chainId: 31337, ...creation }))
    ).toEqual([r1.id, rehearsal.id])
    expect(
      ids(
        getSliceWalletCreationProfiles({
          chainId: 31337,
          factoryVersion: rehearsal.id,
          ...creation
        })
      )
    ).toEqual([rehearsal.id, r1.id])
    // A chain that doesn't run the rehearsal answers r1 alone.
    expect(
      ids(
        getSliceWalletCreationProfiles({
          chainId: 8453,
          factoryVersion: rehearsal.id,
          ...creation
        })
      )
    ).toEqual([r1.id])
    for (const named of [
      { factory: stranger, rootValidator: r1.addresses.rootValidator },
      { factory: r1.addresses.factory, rootValidator: stranger }
    ])
      expect(
        getSliceWalletCreationProfiles({ chainId: 31337, ...named })
      ).toEqual([])
  })

  test("reads a root's profile from the validator the chain names, the account's own while it is that root's", () => {
    const rootValidator = r1.addresses.rootValidator
    expect(
      resolveSliceWalletRootProfile({ chainId: 31337, rootValidator })?.id
    ).toBe(r1.id)
    expect(
      resolveSliceWalletRootProfile({
        chainId: 31337,
        factoryVersion: rehearsal.id,
        rootValidator
      })?.id
    ).toBe(rehearsal.id)
    expect(
      resolveSliceWalletRootProfile({
        chainId: 8453,
        factoryVersion: rehearsal.id,
        rootValidator
      })?.id
    ).toBe(r1.id)
    expect(
      resolveSliceWalletRootProfile({ chainId: 31337, rootValidator: stranger })
    ).toBeNull()
  })

  test("lists the profiles whose keys an account takes: those of its root and modules the chain runs, oldest first", () => {
    for (const factoryVersion of [r1.id, rehearsal.id])
      expect(
        ids(getSliceWalletKeyProfiles({ chainId: 31337, factoryVersion }))
      ).toEqual([r1.id, rehearsal.id])
    expect(
      ids(getSliceWalletKeyProfiles({ chainId: 8453, factoryVersion: r1.id }))
    ).toEqual([r1.id])
  })

  test("makes an account's new keys under the newest of them whose verifiers the chain runs", () => {
    // Locally the rehearsal stands in for the Foundation's verifier, so an
    // r1 account's new keys name it.
    for (const factoryVersion of [r1.id, rehearsal.id])
      expect(
        resolveSliceWalletKeyProfile({ chainId: 31337, factoryVersion }).id
      ).toBe(rehearsal.id)
    // A production chain answers r1 until another profile is released
    // there: it runs no other, whether or not it records r1's leanSPHINCS
    // verifier (held back there).
    for (const chainId of [1, 10, 8453, 42161])
      expect(
        resolveSliceWalletKeyProfile({ chainId, factoryVersion: r1.id }).id
      ).toBe(r1.id)
    const lookup = chains.getSliceWalletChainPolicy
    const recorded = lookup(8453)
    const policy = spyOn(
      chains,
      "getSliceWalletChainPolicy"
    ).mockImplementation((chainId: number) =>
      chainId === 8453
        ? {
            ...recorded,
            contracts: {
              ...recorded.contracts,
              leanSphincsVerifier: {
                ...recorded.contracts.leanSphincsVerifier,
                runtimeCodeHash: `0x${"11".repeat(32)}`
              }
            }
          }
        : lookup(chainId)
    )
    try {
      expect(
        resolveSliceWalletKeyProfile({ chainId: 8453, factoryVersion: r1.id })
          .id
      ).toBe(r1.id)
    } finally {
      policy.mockRestore()
    }
  })
})
