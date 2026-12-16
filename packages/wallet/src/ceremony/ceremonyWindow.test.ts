import { afterEach, describe, expect, it, jest, mock } from "bun:test"
import type { SliceWalletProtocolValue } from "../protocol/index"
import {
  createSliceWalletCeremonyBroker,
  requireSliceWalletPopupGesture
} from "./broker"
import {
  claimRequestedCeremonyWindow,
  hasRequestedCeremonyWindow,
  listenForCeremonyWindowRequest
} from "./ceremonyWindow"
import { openSliceWalletCeremonyChannel } from "./popup"

const origin = "https://id.slice.so"
const nonce = `0x${"11".repeat(32)}` as const
const name = "slice-wallet-connect"
const request = {
  nonce,
  reason: "capability_unsupported",
  type: "slice-wallet:popup-required",
  version: 1
} satisfies SliceWalletProtocolValue

const fixture = ({ blocked = false } = {}) => {
  const source = Object.create(null) as WindowProxy
  const location = { href: "about:blank" }
  let closed = false
  const popup = Object.assign(Object.create(null) as WindowProxy, {
    close: mock(() => {
      closed = true
    }),
    location
  })
  Object.defineProperty(popup, "closed", { get: () => closed })
  const window = Object.assign(new EventTarget() as Window, {
    location: { hostname: "shop.example", protocol: "https:" },
    navigator: { userAgent: "Mozilla/5.0 Version/18.5 Safari/605.1.15" },
    open: mock(() => (blocked ? null : popup))
  })
  const { port1, port2 } = new MessageChannel()
  const heard: SliceWalletProtocolValue[] = []
  port1.addEventListener("message", (event) => heard.push(event.data))
  const stop = listenForCeremonyWindowRequest({
    name,
    nonce,
    origin,
    port: port1,
    source,
    window
  })
  const send = (
    data: SliceWalletProtocolValue,
    from: { origin?: string; source?: WindowProxy } = {}
  ) =>
    window.dispatchEvent(
      Object.assign(new Event("message"), { data, origin, source, ...from })
    )
  return {
    end: () => {
      stop()
      port1.close()
      port2.close()
    },
    heard,
    location,
    popup,
    send,
    window
  }
}

afterEach(() => {
  jest.useRealTimers()
})

describe("a window opened for a frame's tap", () => {
  it("opens while the message is handled, and the ceremony goes on in it at once", async () => {
    const f = fixture()
    f.send({ ...request, step: "create" })
    // Safari blocks a window opened any later than this.
    expect(f.window.open).toHaveBeenCalledTimes(1)
    expect(f.heard).toEqual([request])

    const broker = createSliceWalletCeremonyBroker()
    const continued = requireSliceWalletPopupGesture({
      broker,
      kind: "connect",
      reason: "capability_unsupported",
      resume: async () => {
        openSliceWalletCeremonyChannel({
          ceremonyBroker: broker,
          ceremonyKind: "connect",
          mode: "popup",
          nonce,
          path: "/ceremony/connect?chainId=8453",
          popupName: name,
          window: f.window
        }).catch(() => undefined)
        return nonce
      }
    })
    await expect(continued).resolves.toBe(nonce)
    expect(broker.getPending()).toBeNull()
    expect(f.window.open).toHaveBeenCalledTimes(1)
    expect(f.location.href).toBe(
      `${origin}/ceremony/connect?chainId=8453#nonce=${nonce}&step=create`
    )
    expect(hasRequestedCeremonyWindow()).toBe(false)
    broker.cancel()
    f.popup.close()
    f.end()
  })

  it("listens only to its own frame's request for this ceremony", () => {
    const f = fixture()
    f.send(request, { origin: "https://evil.example" })
    f.send(request, { source: Object.create(null) as WindowProxy })
    f.send({ ...request, nonce: `0x${"22".repeat(32)}` })
    f.send({ ...request, step: "recover" })
    f.send({ type: "slice-wallet:ceremony-ready", version: 1 })
    expect(f.window.open).not.toHaveBeenCalled()
    expect(f.heard).toEqual([])
    f.end()
  })

  it("asks for a tap on the page where the browser blocks the window", () => {
    const f = fixture({ blocked: true })
    f.send(request)
    expect(f.heard).toEqual([request])
    const broker = createSliceWalletCeremonyBroker()
    const resume = mock(async () => nonce)
    requireSliceWalletPopupGesture({
      broker,
      kind: "connect",
      reason: "capability_unsupported",
      resume
    }).catch(() => undefined)
    expect(resume).not.toHaveBeenCalled()
    expect(broker.getPending()?.kind).toBe("connect")
    broker.cancel()
    f.end()
  })

  it("closes a window no ceremony claims", () => {
    jest.useFakeTimers()
    const f = fixture()
    f.send(request)
    expect(claimRequestedCeremonyWindow(f.window, "slice-checkout")).toBeNull()
    expect(hasRequestedCeremonyWindow()).toBe(true)
    jest.advanceTimersByTime(10_000)
    expect(f.popup.close).toHaveBeenCalledTimes(1)
    expect(hasRequestedCeremonyWindow()).toBe(false)
    f.end()
  })
})
