/**
 * The embedded signer, as `#lean-sphincs-wasm` resolves on Workers, which
 * compile no WebAssembly at run time: none, so a Worker passes the signer's
 * module (`@slicekit/wallet/lean-sphincs/signer.wasm`) as `{ wasm }`.
 */
export const leanSphincsSignerWasm: string = (() => {
  throw new Error(
    "Workers compile no WebAssembly at run time: pass @slicekit/wallet/lean-sphincs/signer.wasm as { wasm }."
  )
})()
