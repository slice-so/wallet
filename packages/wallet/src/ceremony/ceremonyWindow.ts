import type { Hex } from "viem"
import type { SliceWalletProtocolValue } from "../protocol/index"
import type {
  SliceWalletCeremonySurface,
  SliceWalletCeremonyWindowRequestMessage,
  SliceWalletCeremonyWindowStep
} from "../types"
import { parseSliceWalletCeremonyWindowRequestMessage } from "./protocol"

/** How long a window opened for a frame's tap waits for its ceremony. */
const claimTimeoutMs = 10_000

const popupFeatures = (window: Window) => {
  const mobile =
    typeof window.matchMedia === "function" &&
    window.matchMedia("(max-width: 640px)").matches
  return mobile ? undefined : "popup,width=760,height=800"
}

/**
 * Opens an inherited-origin document first so extension-owned callers retain
 * an opener bridge after Chrome navigates the window to the web ceremony.
 * Null where the browser blocked it.
 */
export const openCeremonyWindow = (window: Window, name: string) =>
  window.open("", name, popupFeatures(window))

type RequestedWindow = {
  name: string
  opener: Window
  popup: Window
  step?: SliceWalletCeremonyWindowStep
  timeout: ReturnType<typeof setTimeout>
}

// One tap asks for one window: a later request replaces an unclaimed one.
let requested: RequestedWindow | null = null

const takeRequested = () => {
  const current = requested
  requested = null
  if (current !== null) clearTimeout(current.timeout)
  return current
}

/** Whether a frame's tap already opened the window its ceremony goes on in. */
export const hasRequestedCeremonyWindow = () =>
  requested !== null && !requested.popup.closed

/** The window a frame's tap opened for the ceremony `name`, once. */
export const claimRequestedCeremonyWindow = (opener: Window, name: string) => {
  if (
    requested === null ||
    requested.opener !== opener ||
    requested.name !== name
  )
    return null
  const current = takeRequested()
  return current === null || current.popup.closed
    ? null
    : { popup: current.popup, step: current.step }
}

/**
 * Opens the window a ceremony's frame asks for, inside the tap the person
 * made in it. Safari lets this page open one only while it handles a window
 * message the frame sent from its tap: never from the ceremony's port, and
 * not a moment later. The ceremony then hears `popup-required` on its port,
 * as from any frame, and goes on in the window already open
 * (`requireSliceWalletPopupGesture`). Where the browser blocks the window
 * anyway, the host asks for a tap of its own.
 */
export const listenForCeremonyWindowRequest = ({
  name,
  nonce,
  origin,
  port,
  source,
  window
}: {
  name: string
  nonce: Hex
  origin: string
  port: MessagePort
  source: SliceWalletCeremonySurface["source"]
  window: Window
}) => {
  const stop = () => window.removeEventListener("message", onMessage)
  const onMessage = (event: MessageEvent<SliceWalletProtocolValue>) => {
    if (event.source !== source || event.origin !== origin) return
    let request: SliceWalletCeremonyWindowRequestMessage
    try {
      request = parseSliceWalletCeremonyWindowRequestMessage(event.data)
    } catch {
      return
    }
    if (request.nonce !== nonce) return
    stop()
    takeRequested()?.popup.close()
    const popup = openCeremonyWindow(window, name)
    if (popup !== null)
      requested = {
        name,
        opener: window,
        popup,
        ...(request.step === undefined ? {} : { step: request.step }),
        timeout: setTimeout(
          () => takeRequested()?.popup.close(),
          claimTimeoutMs
        )
      }
    const { step: _step, ...required } = request
    port.dispatchEvent(new MessageEvent("message", { data: required }))
  }
  window.addEventListener("message", onMessage)
  return stop
}
