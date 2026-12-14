import { describe, expect, test } from "bun:test"
import {
  getSliceWalletAccountTargetSettings,
  holdsSliceWalletAccountTarget
} from "./accountTarget"
import { buildSliceWalletAccountTargetCalls } from "./accountTargetCalls"
import {
  holdsSliceWalletRecoveryMethod,
  holdsSliceWalletRecoveryModules
} from "./accountTargetRecovery"
import {
  encodeKernelInstallPackagesCall,
  getKernelPermissionInstalls
} from "./protocol/kernel"
import { createRecoveryPermission } from "./protocol/recovery"
import type {
  SliceWalletAccountTarget,
  SliceWalletAccountTargetRecovery
} from "./protocol/types/accountTarget"
import {
  account,
  type Chain,
  chainId,
  chainWith,
  creation,
  firstRecovery,
  markerNames,
  nameOf,
  nextRecovery,
  recoveryUninstall,
  stateFor,
  target
} from "./rotation/test/accountTargetWorld"

const recoveryMethods = [firstRecovery, nextRecovery]

/**
 * What an owner installs at `method`'s id: Slice's recovery modules, with
 * its own guardian, or the method's guardians under a timelock of a second.
 */
const plant = (
  method: SliceWalletAccountTargetRecovery,
  with_: "guardians" | "timelock"
) => {
  const permission = createRecoveryPermission({
    chainId,
    recoveryGuardians:
      with_ === "guardians"
        ? {
            guardians: [
              {
                address: "0x00000000000000000000000000000000000000C3",
                weight: 1
              }
            ],
            threshold: 1
          }
        : method.recoveryGuardians,
    ...(with_ === "timelock" ? { recoveryTimelock: { delaySec: 1 } } : {})
  })
  return {
    data: encodeKernelInstallPackagesCall(
      getKernelPermissionInstalls({ ...permission, id: method.permissionId })
    ),
    to: account,
    value: 0n
  }
}

const build = async (chain: Chain, of: SliceWalletAccountTarget) =>
  buildSliceWalletAccountTargetCalls({
    chainId,
    creation,
    recoveryMethods,
    state: (await stateFor(chain, of)).state,
    target: of
  })

const inLine = async (chain: Chain, of: SliceWalletAccountTarget) =>
  holdsSliceWalletAccountTarget({
    creation,
    recoveryMethods,
    state: (await stateFor(chain, of)).state,
    target: of
  })

describe("a permission an owner installs at a recovery method's id", () => {
  test("is not the method, whichever of its guardians or timelock differs", async () => {
    for (const with_ of ["guardians", "timelock"] as const) {
      const chain = chainWith()
      expect(chain.execute([plant(nextRecovery, with_)])).toBe(true)
      const { state } = await stateFor(chain, target())
      // Slice's modules are there, so a change can take it off.
      expect(
        holdsSliceWalletRecoveryModules(state, nextRecovery.permissionId)
      ).toBe(true)
      expect(
        holdsSliceWalletRecoveryMethod({ method: nextRecovery, state })
      ).toBe(false)
      // The method the account was created with is held as it installs it.
      expect(
        holdsSliceWalletRecoveryMethod({ method: firstRecovery, state })
      ).toBe(true)
      expect(
        getSliceWalletAccountTargetSettings({
          creation,
          recoveryMethods,
          state
        }).recovery
      ).toEqual([firstRecovery])
    }
  })

  test("is taken off where the target names another method", async () => {
    const chain = chainWith()
    expect(chain.execute([plant(nextRecovery, "guardians")])).toBe(true)
    const of = target()
    expect(await inLine(chain, of)).toBe(false)
    const [operation = []] = (await build(chain, of)).operations
    expect(operation.map(nameOf)).toEqual([
      ...recoveryUninstall,
      ...markerNames
    ])
    expect(chain.execute(operation)).toBe(true)
    expect(await inLine(chain, of)).toBe(true)
  })

  test("is taken off at the target's own method's id, which is never installed again", async () => {
    const chain = chainWith()
    expect(chain.execute([plant(nextRecovery, "guardians")])).toBe(true)
    const of = target({ recovery: nextRecovery, version: 2 })
    expect(await inLine(chain, of)).toBe(false)
    // The planted permission and the earlier method go; nothing installs
    // at an id Kernel holds.
    const [operation = []] = (await build(chain, of)).operations
    expect(operation.map(nameOf)).toEqual([
      ...recoveryUninstall,
      ...recoveryUninstall,
      ...markerNames
    ])
    expect(chain.execute(operation)).toBe(true)
    // ScopedCallPolicy refuses the id for good (removed, as the contract
    // marks it on the uninstall): the chain stays without the method until
    // recovery is set up again, and no change tries it.
    chain.model.mutate(({ setCallPolicyStatus }) =>
      setCallPolicyStatus(nextRecovery.permissionId, 2)
    )
    const { state } = await stateFor(chain, of)
    expect(
      state.permissions.get(nextRecovery.permissionId.toLowerCase())
    ).toMatchObject({
      installed: false,
      unused: false
    })
    expect(await inLine(chain, of)).toBe(false)
    expect((await build(chain, of)).operations).toEqual([])
  })

  test("leaves the method installed where its id was never used", async () => {
    const chain = chainWith()
    const of = target({ recovery: nextRecovery, version: 2 })
    const [operation = []] = (await build(chain, of)).operations
    expect(operation.map(nameOf)).toEqual([
      ...recoveryUninstall,
      "installModule",
      ...markerNames
    ])
    expect(chain.execute(operation)).toBe(true)
    expect(await inLine(chain, of)).toBe(true)
  })
})
