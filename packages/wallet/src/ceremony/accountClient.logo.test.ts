import { describe, expect, test } from "bun:test"
import type { SliceWalletAccountSurfaceCache } from "../types"
import { prewarmSliceWalletAccount } from "./accountClient"

const origin = "https://app.example"

/** The app's page, declaring `icons` in its document. */
const page = (icons: readonly string[]) => {
  const document = Object.assign(Object.create(null) as Document, {
    baseURI: `${origin}/`,
    querySelectorAll: () =>
      icons.map((href) => ({
        getAttribute: (name: string) => (name === "href" ? href : null),
        rel: "icon",
        type: "image/svg+xml"
      }))
  })
  return Object.assign(Object.create(null) as Window, {
    crypto: globalThis.crypto,
    document,
    location: { origin }
  })
}

/** The logo the prepared sign-in opens with: its path's `appLogo`. */
const preparedLogo = (window: Window, appLogo?: string) => {
  const paths: string[] = []
  const surfaceCache = Object.assign(
    Object.create(null) as SliceWalletAccountSurfaceCache,
    {
      warm: (input: { path: string }) => {
        paths.push(input.path)
      }
    }
  )
  prewarmSliceWalletAccount({ appLogo, chainId: 8453, surfaceCache, window })
  const [path] = paths
  if (path === undefined) throw new Error("Nothing was prepared.")
  return new URL(path, origin).searchParams.get("appLogo")
}

describe("the app logo a sign-in opens with", () => {
  test("is the app's own logo, over its page's icons", () => {
    expect(preparedLogo(page(["/app-logo.svg"]), "/connector-logo.svg")).toBe(
      `${origin}/connector-logo.svg`
    )
  })

  test("is its page's icon where the app gave none, or none that is safe", () => {
    for (const appLogo of [undefined, "javascript:alert(1)"])
      expect(preparedLogo(page(["/app-logo.svg"]), appLogo)).toBe(
        `${origin}/app-logo.svg`
      )
  })

  test("is left to Slice ID where neither gives one", () => {
    expect(preparedLogo(page([]))).toBeNull()
  })
})
