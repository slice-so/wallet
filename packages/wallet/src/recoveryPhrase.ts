import { entropyToMnemonic, mnemonicToEntropy } from "@scure/bip39"
import { wordlist } from "@scure/bip39/wordlists/english.js"
import { bytesToHex } from "viem"

/** Independent of every owner seed. The words are a recovery guardian secret. */
export const createSliceWalletRecoveryPhrase = () => {
  const entropy = crypto.getRandomValues(new Uint8Array(32))
  try {
    return entropyToMnemonic(entropy, wordlist)
  } finally {
    entropy.fill(0)
  }
}

const label = new TextEncoder().encode(
  "Slice ID recovery phrase: account seed v1"
)

/** Import the BIP-39 entropy once when searching many account positions. */
export const openRecoveryPhrase = async (phrase: string) => {
  const normalized = phrase.trim().split(/\s+/u)
  if (normalized.length !== 24)
    throw new Error("A Slice ID recovery phrase has 24 words.")
  const entropy = mnemonicToEntropy(normalized.join(" "), wordlist)
  try {
    const material = await crypto.subtle.importKey(
      "raw",
      new Uint8Array(entropy),
      "HKDF",
      false,
      ["deriveBits"]
    )
    return async (position: number) => {
      if (!Number.isInteger(position) || position < 0 || position > 0xffffffff)
        throw new Error("Recovery phrase position is outside uint32.")
      const info = new Uint8Array(label.length + 4)
      info.set(label)
      new DataView(info.buffer).setUint32(label.length, position, false)
      const seed = new Uint8Array(
        await crypto.subtle.deriveBits(
          { name: "HKDF", hash: "SHA-256", info, salt: new Uint8Array(32) },
          material,
          256
        )
      )
      try {
        return bytesToHex(seed)
      } finally {
        seed.fill(0)
      }
    }
  } finally {
    entropy.fill(0)
  }
}

/** A phrase position is independent of the Kernel account index. */
export const deriveSliceWalletRecoveryPhraseSeed = async (
  phrase: string,
  position: number
) => (await openRecoveryPhrase(phrase))(position)
