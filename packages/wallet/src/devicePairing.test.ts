import { expect, test } from "bun:test"
import {
  joinSliceWalletDevicePairing,
  openSliceWalletDevicePairing
} from "./devicePairing"
import { generateSliceWalletLocalOwner } from "./protocol/localOwner"

const account = "0x1111111111111111111111111111111111111111" as const
const newKey = async () =>
  (await generateSliceWalletLocalOwner({ saveSeed: async () => {} })).publicKey
const offer = {
  deviceId: crypto.randomUUID(),
  deviceName: "Home",
  owners: [{ account, publicKey: await newKey() }],
  spareKeys: []
}
for (const mode of ["qr", "typed"] as const) {
  test(
    mode +
      " links two devices once and authenticates a fresh key for each account",
    async () => {
      const existing = openSliceWalletDevicePairing(mode)
      const joining = joinSliceWalletDevicePairing(existing.code)
      expect(joining.sessionId).toBe(existing.sessionId)
      const host = await existing.connect(joining.share)
      const device = await joining.connect(existing.share)
      await expect(existing.connect(joining.share)).rejects.toThrow()
      const invitation = await host.send(offer)
      expect(await device.receive(invitation)).toEqual(offer)
      const publicKey = await newKey()
      const answer = {
        deviceId: crypto.randomUUID(),
        deviceName: "Office",
        owners: [{ account, publicKey }],
        spareKeys: []
      }
      const keys = await device.send(answer)
      expect(await host.receive(keys)).toEqual(answer)
      await expect(host.receive(keys)).rejects.toThrow()
      await expect(device.send(answer)).rejects.toThrow()
    }
  )
  test(
    mode +
      " refuses an incorrect secret, a second attempt, and reflected ciphertext",
    async () => {
      const existing = openSliceWalletDevicePairing(mode)
      const wrong = joinSliceWalletDevicePairing(
        existing.code.slice(0, -1) + (existing.code.endsWith("0") ? "1" : "0")
      )
      const host = await existing.connect(wrong.share)
      const peer = await wrong.connect(existing.share)
      const box = await host.send(offer)
      await expect(peer.receive(box)).rejects.toThrow()
      await expect(peer.receive(box)).rejects.toThrow()
      await expect(host.receive(box)).rejects.toThrow()
    }
  )
}

test("a device answers with its own id and fresh keys", async () => {
  const answerWith = async (changed: object) => {
    const existing = openSliceWalletDevicePairing("qr")
    const joining = joinSliceWalletDevicePairing(existing.code)
    const host = await existing.connect(joining.share)
    const device = await joining.connect(existing.share)
    await device.receive(await host.send(offer))
    return device.send({
      ...offer,
      deviceId: crypto.randomUUID(),
      owners: [{ account, publicKey: await newKey() }],
      ...changed
    })
  }
  await answerWith({})
  await expect(answerWith({ deviceId: offer.deviceId })).rejects.toThrow()
  await expect(answerWith({ owners: offer.owners })).rejects.toThrow()
  await expect(answerWith({ deviceName: "  " })).rejects.toThrow()
})
