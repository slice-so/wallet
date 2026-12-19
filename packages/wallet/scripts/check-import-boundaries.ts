import { relative, resolve, sep } from "node:path"
import { isStringLiteralLikeNode } from "typescript/ast"
import { API } from "typescript/async"

const defaultPackageRoot = resolve(import.meta.dir, "..")

export const getSliceWalletSourceImportBoundaryViolations = async ({
  compiler,
  filePath,
  packageRoot,
  sourceRoot,
  sourceText
}: {
  compiler: API
  filePath: string
  packageRoot: string
  sourceRoot: string
  sourceText: string
}) => {
  const violations: string[] = []
  const relativePath = relative(packageRoot, filePath).split(sep).join("/")
  const isProtocol = relativePath.startsWith("src/protocol/")
  const isExecution =
    relativePath.startsWith("src/execution/") ||
    relativePath.startsWith("src/protocol/execution/")
  await using file = await compiler.createSourceFile(filePath, sourceText)
  const checkSpecifier = (specifier: string) => {
    if (
      (specifier === "@slicekit/abi" ||
        specifier === "@slicekit/abi/deployments") &&
      isExecution
    ) {
      return
    }
    // The wallet contracts' ABIs, generated from their sources.
    if (specifier === "@slicekit/abi/wallet") return
    if (
      specifier === "react" ||
      specifier.startsWith("react/") ||
      specifier === "wagmi" ||
      specifier.startsWith("wagmi/") ||
      specifier === "@wagmi/core" ||
      specifier.startsWith("@wagmi/core/")
    ) {
      violations.push(
        `${relativePath} imports browser integration module "${specifier}"`
      )
      return
    }
    // Slice's service origins, by name: its source-only build reads the app's
    // environment, so no module may bypass it with a relative import.
    if (specifier === "@slicekit/wallet/service-origins") return
    if (specifier.startsWith("@slice/") || specifier.startsWith("@slicekit/")) {
      violations.push(
        `${relativePath} imports internal Slice package "${specifier}"`
      )
      return
    }
    // Kernel v4 encoding and the SmartAccount implementation are owned here;
    // the ZeroDev SDKs must not return.
    if (specifier.startsWith("@zerodev/")) {
      violations.push(`${relativePath} imports a ZeroDev SDK "${specifier}"`)
      return
    }
    if (!specifier.startsWith(".")) return

    const resolvedImport = resolve(filePath, "..", specifier)
    const serviceOriginsRoot = resolve(sourceRoot, "serviceOrigins")
    if (
      !relativePath.startsWith("src/serviceOrigins/") &&
      resolvedImport.startsWith(`${serviceOriginsRoot}${sep}`)
    ) {
      violations.push(
        `${relativePath} imports Slice's service origins relatively via "${specifier}"; import "@slicekit/wallet/service-origins"`
      )
      return
    }
    const protocolRoot = resolve(sourceRoot, "protocol")
    if (
      isProtocol &&
      resolvedImport !== protocolRoot &&
      !resolvedImport.startsWith(`${protocolRoot}${sep}`)
    ) {
      violations.push(
        `${relativePath} escapes the wallet protocol boundary via "${specifier}"`
      )
      return
    }
    const reactRoot = resolve(sourceRoot, "react")
    if (
      isExecution &&
      (resolvedImport === reactRoot ||
        resolvedImport.startsWith(`${reactRoot}${sep}`))
    ) {
      violations.push(
        `${relativePath} imports the React layer from the execution layer via "${specifier}"`
      )
      return
    }
    if (
      resolvedImport !== sourceRoot &&
      !resolvedImport.startsWith(`${sourceRoot}${sep}`)
    ) {
      violations.push(
        `${relativePath} escapes the wallet source boundary via "${specifier}"`
      )
    }
  }

  // TypeScript groups static and dynamic imports separately. Report both,
  // including type-only references, in source order.
  for (const specifier of file.sourceFile.imports.toSorted(
    (a, b) => a.pos - b.pos
  )) {
    if (isStringLiteralLikeNode(specifier)) checkSpecifier(specifier.text)
  }
  return violations
}

export const checkSliceWalletImportBoundaries = async ({
  packageRoot = defaultPackageRoot,
  sourceRoot = resolve(packageRoot, "src")
}: {
  packageRoot?: string
  sourceRoot?: string
} = {}) => {
  const sourceGlob = new Bun.Glob("**/*.{ts,tsx}")
  await using compiler = new API()
  const violations: string[] = []

  for await (const relativePath of sourceGlob.scan({
    absolute: false,
    cwd: sourceRoot,
    onlyFiles: true
  })) {
    const filePath = resolve(sourceRoot, relativePath)
    violations.push(
      ...(await getSliceWalletSourceImportBoundaryViolations({
        compiler,
        filePath,
        packageRoot,
        sourceRoot,
        sourceText: await Bun.file(filePath).text()
      }))
    )
  }

  return violations
}

if (import.meta.main) {
  const violations = await checkSliceWalletImportBoundaries()
  if (violations.length > 0) {
    for (const violation of violations) console.error(violation)
    process.exitCode = 1
  }
}
