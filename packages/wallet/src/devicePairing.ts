import { ristretto255 } from "@cipherman/pake-js/cpace"
import {
  type Address,
  bytesToHex,
  type Hex,
  hexToBytes,
  isAddress,
  isHex
} from "viem"
import * as z from "zod/mini"
import {
  sliceWalletPairingBoxSchema,
  sliceWalletPairingCiphertextBytes
} from "./protocol/devicePairing"
import { readSliceWalletLocalOwnerKey } from "./protocol/localOwner"

const utf8 = new TextEncoder()
const context = "Slice ID device pairing v1"
const address = z.custom<Address>(
  (value) => typeof value === "string" && isAddress(value)
)
const local = z.custom<Hex>(
  (value) =>
    isHex(value, { strict: true }) &&
    readSliceWalletLocalOwnerKey(value) !== null
)
/**
 * What each device tells the other: its own name and lasting id, by which a
 * device linked to several accounts is later removed from all of them, and
 * its key on each account.
 */
const device = z.strictObject({
  deviceId: z.string().check(z.uuid()),
  deviceName: z.string().check(
    z.minLength(1),
    z.maxLength(64),
    z.regex(/^[^\p{Cc}\p{Cf}]+$/u),
    z.refine((name) => name.trim().length > 0)
  ),
  owners: z
    .array(
      z.strictObject({
        account: address,
        publicKey: local,
        // Encrypted with the account and its new owner, never sent separately.
        // An uncompressed P-256 point and a random 32-byte binding.
        contact: z.optional(
          z.custom<Hex>(
            (v) => typeof v === "string" && /^0x04[\da-f]{192}$/.test(v)
          )
        )
      })
    )
    .check(z.minLength(1), z.maxLength(16)),
  spareKeys: z.array(local).check(z.maxLength(4))
})
type Device = z.infer<typeof device>
type Box = z.infer<typeof sliceWalletPairingBoxSchema>

const distinct = (values: readonly string[]) => {
  if (
    new Set(values.map((value) => value.toLowerCase())).size !== values.length
  )
    throw new Error("Pairing requires distinct accounts and device keys.")
}

const verifyOffer = (message: Device) => {
  distinct(message.owners.map((owner) => owner.account))
  distinct([
    ...message.spareKeys,
    ...message.owners.map((owner) => owner.publicKey)
  ])
  return message
}
const verifyReply = (message: Device, invitation: Device) => {
  const { owners, spareKeys } = message
  if (
    message.deviceId === invitation.deviceId ||
    owners.length !== invitation.owners.length ||
    owners.some(
      ({ account }, index) =>
        account.toLowerCase() !==
        invitation.owners[index]?.account.toLowerCase()
    )
  )
    throw new Error("The new device did not answer for the requested accounts.")
  distinct([
    ...invitation.spareKeys,
    ...invitation.owners.map((owner) => owner.publicKey),
    ...spareKeys,
    ...owners.map((owner) => owner.publicKey)
  ])
  return message
}

/** One send and one receive, including failed attempts. Neither side offers a guessing oracle. */
const channel = async (secret: Uint8Array, sessionId: Hex, host: boolean) => {
  const material = await crypto.subtle.importKey(
    "raw",
    new Uint8Array(secret),
    "HKDF",
    false,
    ["deriveKey"]
  )
  const params = (direction: "offer" | "reply") =>
    utf8.encode(`${context} ${direction}`)
  const key = (info: Uint8Array<ArrayBuffer>) =>
    crypto.subtle.deriveKey(
      {
        name: "HKDF",
        hash: "SHA-256",
        info,
        salt: new Uint8Array(hexToBytes(sessionId))
      },
      material,
      { name: "AES-GCM", length: 256 },
      false,
      ["encrypt", "decrypt"]
    )
  let sent = false
  let received = false
  let invitation: Device | undefined
  const send = async (input: Device): Promise<Box> => {
    if (sent) throw new Error("No outgoing pairing message expected.")
    sent = true
    const message = device.parse(input)
    if (host) invitation = verifyOffer(message)
    else if (invitation) verifyReply(message, invitation)
    else throw new Error("Missing pairing offer.")
    const plaintext = utf8.encode(JSON.stringify(message))
    if (plaintext.length + 16 > sliceWalletPairingCiphertextBytes)
      throw new Error("Pairing message too large.")
    const iv = crypto.getRandomValues(new Uint8Array(12))
    const additionalData = params(host ? "offer" : "reply")
    const sealed = await crypto.subtle.encrypt(
      { name: "AES-GCM", iv, additionalData },
      await key(additionalData),
      plaintext
    )
    return {
      ciphertext: bytesToHex(new Uint8Array(sealed)),
      iv: bytesToHex(iv)
    }
  }
  const receive = async (input: Box) => {
    if (received || (host && !invitation))
      throw new Error("No incoming pairing message expected.")
    received = true
    const { ciphertext, iv } = sliceWalletPairingBoxSchema.parse(input)
    const additionalData = params(host ? "reply" : "offer")
    const plaintext = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: new Uint8Array(hexToBytes(iv)), additionalData },
      await key(additionalData),
      new Uint8Array(hexToBytes(ciphertext))
    )
    const message = device.parse(
      JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(plaintext))
    )
    if (host && invitation) return verifyReply(message, invitation)
    invitation = verifyOffer(message)
    return invitation
  }
  return { receive, send }
}

const pairing = (
  sessionId: Hex,
  secret: Uint8Array,
  typed: boolean,
  host: boolean
) => {
  const sid = hexToBytes(sessionId)
  const pace = typed
    ? ristretto255.init({ PRS: secret, sid, CI: utf8.encode(context) })
    : null
  if (typed) secret.fill(0)
  const share = pace ? bytesToHex(pace.share) : null
  let used = false
  return {
    sessionId,
    share,
    connect: async (peerShare: Hex | null) => {
      if (used) throw new Error("The pairing attempt has ended.")
      used = true
      let shared = secret
      try {
        if (pace) {
          if (
            !peerShare ||
            !isHex(peerShare, { strict: true }) ||
            peerShare.length !== 66 ||
            peerShare.toLowerCase() === share
          )
            throw new Error("Invalid pairing share.")
          shared = ristretto255.deriveIskInitiatorResponder({
            ephemeralSecret: pace.ephemeralSecret,
            ownShare: pace.share,
            peerShare: hexToBytes(peerShare),
            sid,
            role: host ? "initiator" : "responder"
          })
        } else if (peerShare !== null)
          throw new Error("QR pairing takes no password exchange.")
        return await channel(shared, sessionId, host)
      } finally {
        shared.fill(0)
        pace?.ephemeralSecret.fill(0)
      }
    }
  }
}

/** The first part locates the relay session. Only the devices see the secret following it. */
export const openSliceWalletDevicePairing = (mode: "typed" | "qr") => {
  const sessionId = bytesToHex(crypto.getRandomValues(new Uint8Array(8)))
  const typed = mode === "typed"
  const secret = crypto.getRandomValues(new Uint8Array(typed ? 4 : 32))
  const code = typed
    ? `${sessionId.slice(2)}-${bytesToHex(secret).slice(2)}`
    : `slice-id:pair:v1:${sessionId.slice(2)}:${bytesToHex(secret).slice(2)}`
  return { code, ...pairing(sessionId, secret, typed, true) }
}

export const joinSliceWalletDevicePairing = (code: string) => {
  const qr = /^slice-id:pair:v1:([a-f0-9]{16}):([a-f0-9]{64})$/.exec(code)
  const match = qr ?? /^([a-f0-9]{16})-([a-f0-9]{8})$/i.exec(code)
  if (!match) throw new Error("Invalid device pairing code.")
  return pairing(
    `0x${match[1]?.toLowerCase()}`,
    hexToBytes(`0x${match[2]}`),
    !qr,
    false
  )
}
