import { afterAll, mock } from "bun:test"
import { sliceWalletLeanSphincsCurrentVerifier } from "../leanSphincs"
import { createFastTestLeanSphincsLoader } from "./fastLeanSphincsLoader"
import { createFastTestLeanSphincsSigner } from "./fastLeanSphincsSigner"
import { useTestLeanSphincsSigner } from "./testOwnerKey"

/*
 * A Bun test preload (`[test] preload` in a suite's `bunfig.toml`): the fast
 * leanSPHINCS stand-in for the wallet's real signer, through a module mock of
 * its loader, which every import of the loader resolves to (the wallet's
 * sources and `@slicekit/wallet/protocol` alike). Test owners sign with it
 * too. `SLICE_TEST_REAL_LEAN_SPHINCS=1` keeps the real signer throughout.
 */
const loaderPath = "../leanSphincsLoader"

const installed =
  process.env.SLICE_TEST_REAL_LEAN_SPHINCS === "1"
    ? undefined
    : await (async () => {
        const signer = createFastTestLeanSphincsSigner()
        // A copy: mocking the loader replaces its exports in place.
        const real = { ...(await import("../leanSphincsLoader")) }
        const fast = createFastTestLeanSphincsLoader(real, signer)
        mock.module(loaderPath, () => fast)
        useTestLeanSphincsSigner(signer)
        return { fast, real, signer }
      })()

/**
 * Runs the calling test file on the real signer, its loader and test owners
 * alike, and puts the stand-in back once the file's tests ran. Called at the
 * top of a file whose tests are about the real signer itself.
 */
export const useRealLeanSphincsSigner = async () => {
  if (installed === undefined) return
  const { fast, real, signer } = installed
  mock.module(loaderPath, () => real)
  useTestLeanSphincsSigner(
    await real.loadLeanSphincsSigner(sliceWalletLeanSphincsCurrentVerifier)
  )
  afterAll(() => {
    mock.module(loaderPath, () => fast)
    useTestLeanSphincsSigner(signer)
  })
}
