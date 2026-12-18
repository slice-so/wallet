import { type Hex, isHex } from "viem"
import * as z from "zod/mini"

const bytes = (length: number) =>
  z.custom<Hex>(
    (value) => isHex(value, { strict: true }) && value.length === 2 + length * 2
  )
const sessionId = bytes(8)
const share = z.nullable(bytes(32))
export const sliceWalletPairingCiphertextBytes = 8192
export const sliceWalletPairingBoxSchema = z.strictObject({
  iv: bytes(12),
  ciphertext: z.custom<Hex>(
    (value) =>
      isHex(value, { strict: true }) &&
      value.length % 2 === 0 &&
      value.length >= 34 &&
      value.length <= 2 + 2 * sliceWalletPairingCiphertextBytes
  )
})

/** The relay keeps only the peers' public CPace shares and encrypted messages. */
export const sliceWalletPairingHostSchema = z.discriminatedUnion("kind", [
  z.strictObject({ kind: z.literal("open"), sessionId, share }),
  z.strictObject({ kind: z.literal("check"), sessionId }),
  z.strictObject({
    kind: z.literal("offer"),
    sessionId,
    box: sliceWalletPairingBoxSchema
  }),
  z.strictObject({ kind: z.literal("collect"), sessionId })
])
export const sliceWalletPairingJoinSchema = z.discriminatedUnion("kind", [
  z.strictObject({ kind: z.literal("join"), sessionId, share }),
  z.strictObject({ kind: z.literal("read"), sessionId }),
  z.strictObject({
    kind: z.literal("reply"),
    sessionId,
    box: sliceWalletPairingBoxSchema
  })
])
