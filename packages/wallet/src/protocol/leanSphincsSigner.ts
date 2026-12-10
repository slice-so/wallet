import { type Address, bytesToHex, type Hex, hexToBytes, size } from "viem"
import {
  requireSliceWalletLeanSphincsProfile,
  sliceWalletLeanSphincsCurrentVerifier
} from "./leanSphincs"
import type { SliceWalletLeanSphincsSigner } from "./types/leanSphincs"

/*
 * leanSPHINCS signing with Symbolic Software's `leansphincs-rs`
 * (`lean-sphincs/signer.wasm`, unmodified), and the key a passkey's secret
 * gives. Each verifier names its signer and the label its seeds are derived
 * under (`SliceWalletLeanSphincsProfile`): a key signs with its own
 * verifier's.
 * Each owner's leanSPHINCS key comes from its passkey's PRF output, asked
 * for with the input its key names (`getSliceWalletOwnerPrfInput`), the
 * same on every device: it is derived when it signs, and never stored.
 */

/** The PRF input an owner's passkey is asked for where its key carries no salt. */
export const sliceWalletLeanSphincsPrfInput = new Uint8Array(
  new TextEncoder().encode("Slice ID leanSPHINCS v1")
)

/**
 * The PRF input an owner's passkey is asked for, from its key's salt
 * (`readSliceWalletOwnerKey`): the salt itself where the key carries one,
 * 32 random bytes that give the same passkey a leanSPHINCS key unrelated to
 * any other it holds; `sliceWalletLeanSphincsPrfInput` where it carries none.
 * It throws for a salt of another length.
 */
export const getSliceWalletOwnerPrfInput = (
  salt: Hex
): Uint8Array<ArrayBuffer> => {
  if (salt === "0x") return sliceWalletLeanSphincsPrfInput
  if (size(salt) !== 32) throw new Error("An owner's salt is 32 bytes.")
  return new Uint8Array(hexToBytes(salt))
}

/**
 * The PRF input a recovery guardian's passkey is asked for: another input
 * than an owner's, so a passkey that is both an owner and a guardian holds
 * a different leanSPHINCS key in each role.
 */
export const sliceWalletRecoveryGuardianPrfInput = new TextEncoder().encode(
  "Slice ID recovery contact: quantum-safe key"
)

/**
 * The leanSPHINCS seed of a passkey's PRF output for a key under `verifier`
 * (the current deployment's by default): HKDF-SHA-256 under the verifier's
 * label (`seedLabel`), so one secret gives each verifier its own key. It
 * throws for a verifier Slice doesn't know.
 */
export const deriveSliceWalletLeanSphincsSeed = async (
  output: BufferSource,
  verifier: Address = sliceWalletLeanSphincsCurrentVerifier
): Promise<Uint8Array<ArrayBuffer>> => {
  const { seedLabel } = requireSliceWalletLeanSphincsProfile(verifier)
  const material = await crypto.subtle.importKey("raw", output, "HKDF", false, [
    "deriveBits"
  ])
  return new Uint8Array(
    await crypto.subtle.deriveBits(
      {
        hash: "SHA-256",
        info: new TextEncoder().encode(seedLabel),
        name: "HKDF",
        salt: new Uint8Array(32)
      },
      material,
      256
    )
  )
}

/**
 * Authenticators, by AAGUID, whose PRF secret is computed from the passkey's
 * own private key instead of drawn at random (Trussed's `fido-authenticator`,
 * `HMAC(private key, uv)`): Nitrokey 3 xN, Nitrokey 3 AM and Nitrokey
 * Passkey. Whoever takes such a passkey's elliptic-curve key takes its
 * leanSPHINCS key too.
 */
const derivedSecretAaguids: ReadonlySet<Hex> = new Set([
  "0xec99db19cd1f4c06a2a9940f17a6a30b",
  "0x2cd2f727f6ca44da8f485c2e5da000a2",
  "0x9a03e5374cbe4a01b2e2242e0dd9a59b"
])

/**
 * Whether a passkey just created (`PublicKeyCredential`) comes from an
 * authenticator whose PRF secret is its private key's, by the AAGUID its
 * authenticator data names: its leanSPHINCS key would protect nothing the
 * passkey's own key doesn't. A creation that names none (a browser that
 * zeroes it or gives no authenticator data) passes: a secret's origin
 * can't be told from its outputs.
 */
export const isSliceWalletPasskeySecretDerived = (credential: {
  response?: object
}) => {
  const { response } = credential
  if (
    response === undefined ||
    !("getAuthenticatorData" in response) ||
    typeof response.getAuthenticatorData !== "function"
  )
    return false
  // An attestation response's (`AuthenticatorAttestationResponse`).
  const read = response.getAuthenticatorData as () => ArrayBuffer
  const data = new Uint8Array(read.call(response))
  // The RP id hash (32 bytes), flags (1) and counter (4), then the attested
  // credential's AAGUID (16) where the flags set AT (0x40).
  if (data.length < 53 || ((data[32] ?? 0) & 0x40) === 0) return false
  return derivedSecretAaguids.has(bytesToHex(data.subarray(37, 53)))
}

/** The functions `lean-sphincs/signer.wasm` exports. */
type SignerExports = {
  buffer: () => number
  buffer_len: () => number
  clear: () => void
  ls_keygen: () => void
  ls_sign: () => number
  ls_verify: () => number
  memory: WebAssembly.Memory
}

// The signer's one buffer: seed (32), message (32), the key, the signature.
const messageAt = 32
const publicKeyAt = 64

/**
 * The signer for the leanSPHINCS verifier at `verifier` (the current
 * deployment's by default), from that verifier's WebAssembly (`signerWasm`):
 * its bytes, or the module already compiled, as Cloudflare Workers require
 * (they compile no WebAssembly at run time). Its buffer must hold the
 * verifier's key and signature. Each call takes a seed, uses it and zeroes
 * the signer's buffer, where the seed was written. A signature is checked
 * under the key it must verify under before it is answered, so a seed that
 * gives another key signs nothing. It checks signatures too, as the
 * verifier does. It throws for a verifier Slice doesn't know, and for
 * WebAssembly whose buffer isn't the verifier's variant's.
 */
export const createSliceWalletLeanSphincsSigner = async (
  wasm: ArrayBuffer | Uint8Array<ArrayBuffer> | WebAssembly.Module,
  verifier: Address = sliceWalletLeanSphincsCurrentVerifier
): Promise<SliceWalletLeanSphincsSigner> => {
  const { keyBytes, signatureBytes } =
    requireSliceWalletLeanSphincsProfile(verifier)
  const signatureAt = publicKeyAt + keyBytes
  const instance = await WebAssembly.instantiate(
    wasm instanceof WebAssembly.Module ? wasm : await WebAssembly.compile(wasm),
    {}
  )
  const signer = instance.exports as SignerExports
  if (signer.buffer_len() !== signatureAt + signatureBytes)
    throw new Error("This leanSPHINCS signer isn't the verifier's variant.")
  const memory = () =>
    new Uint8Array(signer.memory.buffer, signer.buffer(), signer.buffer_len())
  const run = <Value>(seed: Uint8Array, work: () => Value) => {
    if (seed.length !== 32) throw new Error("A leanSPHINCS seed is 32 bytes.")
    try {
      memory().set(seed)
      return work()
    } finally {
      signer.clear()
    }
  }
  return {
    /** The seed's public key, of the verifier's size. */
    publicKey: (seed: Uint8Array) =>
      run(seed, () => {
        signer.ls_keygen()
        return memory().slice(publicKeyAt, signatureAt)
      }),
    /** The seed's signature of a 32-byte `message`, which `publicKey` verifies. */
    sign: ({
      message,
      publicKey,
      seed
    }: {
      message: Uint8Array
      publicKey: Uint8Array
      seed: Uint8Array
    }) =>
      run(seed, () => {
        if (message.length !== 32 || publicKey.length !== keyBytes)
          throw new Error(
            `A leanSPHINCS message is 32 bytes, and its key ${keyBytes}.`
          )
        memory().set(message, messageAt)
        if (signer.ls_sign() !== 1)
          throw new Error("The leanSPHINCS signer found no signature.")
        memory().set(publicKey, publicKeyAt)
        if (signer.ls_verify() !== 1)
          throw new Error("The leanSPHINCS signature isn't the owner's.")
        return memory().slice(signatureAt, signatureAt + signatureBytes)
      }),
    /**
     * Whether `signature` is `publicKey`'s signature of a 32-byte `message`.
     * Any other size is false.
     */
    verify: ({
      message,
      publicKey,
      signature
    }: {
      message: Uint8Array
      publicKey: Uint8Array
      signature: Uint8Array
    }) => {
      if (
        message.length !== 32 ||
        publicKey.length !== keyBytes ||
        signature.length !== signatureBytes
      )
        return false
      const buffer = memory()
      buffer.set(message, messageAt)
      buffer.set(publicKey, publicKeyAt)
      buffer.set(signature, signatureAt)
      return signer.ls_verify() === 1
    }
  }
}
