import { describe, expect, it, jest, mock } from "bun:test"
import { getSliceServiceOrigin } from "@slicekit/wallet/service-origins"
import { SliceWalletUserGestureRequiredError } from "./broker"
import { openSliceWalletCeremonyChannel } from "./popup"

/** Slice ID's dialog in this page, its document not loaded yet. */
const openDialog = () => {
  const source = Object.assign(Object.create(null) as WindowProxy, {
    postMessage: mock(() => undefined)
  })
  const iframe = Object.assign(Object.create(null) as HTMLIFrameElement, {
    contentWindow: source,
    sandbox: { add: () => undefined },
    style: {}
  })
  const element = () =>
    Object.assign(Object.create(null) as HTMLDivElement, {
      appendChild: () => iframe,
      dataset: {},
      remove: () => undefined,
      setAttribute: () => undefined,
      style: {}
    })
  // The dialog's root is the first element it makes; its backdrop the next.
  const made: HTMLDivElement[] = []
  const document = Object.assign(Object.create(null) as Document, {
    body: { appendChild: (node: Node) => node },
    querySelector: () => null,
    createElement: ((tagName: string) => {
      if (tagName === "iframe") return iframe
      const node = element()
      made.push(node)
      return node
    }) as Document["createElement"]
  })
  const listeners = new Set<(event: MessageEvent) => void>()
  const window = Object.assign(Object.create(null) as Window, {
    addEventListener: ((
      type: string,
      listener: (event: MessageEvent) => void
    ) => {
      if (type === "message") listeners.add(listener)
    }) as Window["addEventListener"],
    isSecureContext: true,
    location: { hostname: "shop.slice.so", protocol: "https:" },
    matchMedia: () => ({ matches: false }),
    navigator: { userAgent: "Mozilla/5.0 Chrome/140.0 Safari/537.36" },
    removeEventListener: ((
      type: string,
      listener: (event: MessageEvent) => void
    ) => {
      if (type === "message") listeners.delete(listener)
    }) as Window["removeEventListener"]
  })
  const opened = openSliceWalletCeremonyChannel({
    document,
    mode: "iframe",
    nonce: `0x${"66".repeat(32)}`,
    path: "/ceremony/connect",
    window
  })
  /** The dialog's document, loaded, announces itself. */
  const ready = () => {
    for (const listener of [...listeners])
      listener({
        data: { type: "slice-wallet:ceremony-ready", version: 1 },
        origin: getSliceServiceOrigin("id"),
        source
      } as never)
  }
  return {
    iframe,
    opened,
    ready,
    root: () => {
      const [root] = made
      if (root === undefined) throw new Error("The dialog made no root.")
      return root
    }
  }
}

describe("a sign-in whose dialog loads slowly", () => {
  it("waits for the dialog, hidden and without an error, and opens it once it loads", async () => {
    jest.useFakeTimers()
    try {
      const { iframe, opened, ready, root } = openDialog()
      let settled = false
      void opened.then(
        () => {
          settled = true
        },
        () => {
          settled = true
        }
      )
      // Five seconds in: still loading, nothing shown, nothing refused.
      jest.advanceTimersByTime(5_000)
      await Promise.resolve()
      expect(settled).toBe(false)
      expect(root().style.visibility).toBe("hidden")
      ready()
      const channel = await opened
      expect(root().style.visibility).toBe("visible")
      expect(iframe.style.visibility).toBe("visible")
      channel.port.close()
    } finally {
      jest.useRealTimers()
    }
  })

  it("gives up only after ten seconds, asking for another tap", async () => {
    jest.useFakeTimers()
    try {
      const { opened } = openDialog()
      const error = opened.catch((reason: Error) => reason)
      jest.advanceTimersByTime(9_999)
      await Promise.resolve()
      jest.advanceTimersByTime(1)
      const failure = await error
      expect(failure).toBeInstanceOf(SliceWalletUserGestureRequiredError)
      expect((failure as SliceWalletUserGestureRequiredError).reason).toBe(
        "visibility_unstable"
      )
    } finally {
      jest.useRealTimers()
    }
  })
})
