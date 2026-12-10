// From the contracts directory: bun test/utils/leanSphincsFixtures.mjs --generate.
// Forge normally reads the checked-in records, with FFI disabled. Only this
// generation run permits Forge to ask the wallet signer for an answer.

import { spawnSync } from "node:child_process"
import {
  existsSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync
} from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const input = process.argv[2]
if (input === "--generate") {
  const directory = mkdtempSync(join(tmpdir(), "slice-wallet-signatures-"))
  const result = spawnSync("forge", ["test", "--ffi"], {
    env: {
      ...process.env,
      SLICE_RECORD_LEAN_SPHINCS: "true",
      SLICE_SIGNER_RECORDS: directory
    },
    stdio: "inherit"
  })
  if (result.status !== 0) {
    rmSync(directory, { recursive: true, force: true })
    process.exit(result.status ?? 1)
  }
  for (const [name, chars] of [
    ["Keys", 64],
    ["Signatures", 128]
  ]) {
    const records = readdirSync(directory)
      .filter((key) => key.length === chars)
      .sort()
    if (!records.length)
      throw new Error("Forge did not request signer fixtures")
    writeFileSync(
      `test/fixtures/leanSphincs${name}.bin`,
      Buffer.concat(
        records.flatMap((key) => [
          Buffer.from(key, "hex"),
          readFileSync(join(directory, key))
        ])
      )
    )
  }
  rmSync(directory, { recursive: true, force: true })
} else {
  if (!/^0x[0-9a-f]{64}(?:[0-9a-f]{64})?$/.test(input))
    throw new Error("Expected seed and optional digest")
  const bytes = Buffer.from(input.slice(2), "hex")
  // The monorepo and the public wallet mirror keep the same WASM beside the contracts.
  const file = [
    "../../slicekit-wallet/lean-sphincs/signer.wasm",
    "../wallet/lean-sphincs/signer.wasm"
  ].find(existsSync)
  if (!file) throw new Error("The wallet signer.wasm is missing")
  const { instance } = await WebAssembly.instantiate(readFileSync(file))
  const signer = instance.exports
  const buffer = () =>
    new Uint8Array(signer.memory.buffer, signer.buffer(), signer.buffer_len())
  buffer().set(bytes)
  if (bytes.length === 32) signer.ls_keygen()
  else if (signer.ls_sign() !== 1) throw new Error("Signing failed")
  const answer = Buffer.from(
    bytes.length === 32 ? buffer().subarray(64, 100) : buffer().subarray(100)
  )
  signer.clear()
  // biome-ignore lint/suspicious/noUndeclaredEnvVars: The fixture generator creates this temporary directory outside Turbo.
  writeFileSync(join(process.env.SLICE_SIGNER_RECORDS, input.slice(2)), answer)
  process.stdout.write(answer.toString("hex"))
}
