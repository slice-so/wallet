import { describe, expect, it } from "bun:test"
import { resolve } from "node:path"
import { API } from "typescript/async"
import {
  checkSliceWalletImportBoundaries,
  getSliceWalletSourceImportBoundaryViolations
} from "./check-import-boundaries"

const packageRoot = resolve(import.meta.dir, "..")
const sourceRoot = resolve(packageRoot, "src")

describe("Slice wallet import boundaries", () => {
  it("keeps the production source tree within its package boundaries", async () => {
    expect(await checkSliceWalletImportBoundaries()).toEqual([])
  }, 15_000)

  it("rejects Slice package imports and relative imports escaping src", async () => {
    await using compiler = new API()
    const violations = await getSliceWalletSourceImportBoundaryViolations({
      compiler,
      filePath: resolve(sourceRoot, "nested/fixture.ts"),
      packageRoot,
      sourceRoot,
      sourceText: [
        'import "@slicekit/abi"',
        'export * from "@slice/database"',
        'import { toCallPolicy } from "@zerodev/permissions/policies"',
        'import { useAccount } from "wagmi"',
        'const external = import("../../outside")',
        'type External = import("@slice/database").SliceWallet'
      ].join("\n")
    })

    expect(violations).toEqual([
      'src/nested/fixture.ts imports internal Slice package "@slicekit/abi"',
      'src/nested/fixture.ts imports internal Slice package "@slice/database"',
      'src/nested/fixture.ts imports a ZeroDev SDK "@zerodev/permissions/policies"',
      'src/nested/fixture.ts imports browser integration module "wagmi"',
      'src/nested/fixture.ts escapes the wallet source boundary via "../../outside"',
      'src/nested/fixture.ts imports internal Slice package "@slice/database"'
    ])
  })

  it("takes the wallet contracts' ABIs from @slicekit/abi/wallet anywhere", async () => {
    await using compiler = new API()
    for (const relativePath of [
      "nested/fixture.ts",
      "protocol/fixture.ts",
      "protocol/execution/fixture.ts"
    ])
      expect(
        await getSliceWalletSourceImportBoundaryViolations({
          compiler,
          filePath: resolve(sourceRoot, relativePath),
          packageRoot,
          sourceRoot,
          sourceText: 'import { timelockPolicyAbi } from "@slicekit/abi/wallet"'
        })
      ).toEqual([])
  })

  it("keeps the protocol subtree runtime-neutral and self-contained", async () => {
    await using compiler = new API()
    const filePath = resolve(sourceRoot, "protocol/execution/fixture.ts")
    expect(
      await getSliceWalletSourceImportBoundaryViolations({
        compiler,
        filePath,
        packageRoot,
        sourceRoot,
        sourceText: [
          'import { getProductsModuleAddress } from "@slicekit/abi/deployments"',
          'import { isAddress } from "viem"',
          'import { policy } from "../policy"'
        ].join("\n")
      })
    ).toEqual([])

    expect(
      await getSliceWalletSourceImportBoundaryViolations({
        compiler,
        filePath,
        packageRoot,
        sourceRoot,
        sourceText: [
          'import { createWallet } from "../../index"',
          'import { authenticate } from "@slicekit/id"',
          'import { useAccount } from "wagmi"'
        ].join("\n")
      })
    ).toEqual([
      'src/protocol/execution/fixture.ts escapes the wallet protocol boundary via "../../index"',
      'src/protocol/execution/fixture.ts imports internal Slice package "@slicekit/id"',
      'src/protocol/execution/fixture.ts imports browser integration module "wagmi"'
    ])
  })

  it("reaches Slice's service origins only through their published entry", async () => {
    await using compiler = new API()
    const check = (relativePath: string, sourceText: readonly string[]) =>
      getSliceWalletSourceImportBoundaryViolations({
        compiler,
        filePath: resolve(sourceRoot, relativePath),
        packageRoot,
        sourceRoot,
        sourceText: sourceText.join("\n")
      })

    expect(
      await check("ceremony/fixture.ts", [
        'import { getSliceServiceOrigin } from "@slicekit/wallet/service-origins"',
        'import type { SliceService } from "../types/serviceOrigins"'
      ])
    ).toEqual([])
    expect(
      await check("protocol/execution/fixture.ts", [
        'import { getSliceServiceOrigin } from "@slicekit/wallet/service-origins"'
      ])
    ).toEqual([])
    expect(
      await check("serviceOrigins/fixture.ts", [
        'import { getSliceServiceOrigin } from "./production"'
      ])
    ).toEqual([])

    expect(
      await check("ceremony/fixture.ts", [
        'import { getSliceServiceOrigin } from "../serviceOrigins/environment"',
        'const origins = import("../serviceOrigins/production")',
        'import { createWallet } from "@slicekit/wallet/protocol"'
      ])
    ).toEqual([
      'src/ceremony/fixture.ts imports Slice\'s service origins relatively via "../serviceOrigins/environment"; import "@slicekit/wallet/service-origins"',
      'src/ceremony/fixture.ts imports Slice\'s service origins relatively via "../serviceOrigins/production"; import "@slicekit/wallet/service-origins"',
      'src/ceremony/fixture.ts imports internal Slice package "@slicekit/wallet/protocol"'
    ])
    expect(
      await check("protocol/execution/fixture.ts", [
        'import { getSliceServiceOrigin } from "../../serviceOrigins/production"'
      ])
    ).toEqual([
      'src/protocol/execution/fixture.ts imports Slice\'s service origins relatively via "../../serviceOrigins/production"; import "@slicekit/wallet/service-origins"'
    ])
  })
})
