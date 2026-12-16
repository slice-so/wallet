/** Pinned to the keys of the two Slice ID extension manifests. */
export const sliceWalletExtensionIds = Object.freeze({
  production: "pjfjffopoeipiphfdpjgihgigfmjjnne",
  development: "jdcifdpmfidcblbghgolnhdilgkccfeo"
})

/** The extension and website share the website's RP ID. Never trust a caller-supplied extension. */
export const getSliceWalletPasskeyOrigins = (idOrigin: string) => {
  const { origin, hostname, protocol } = new URL(idOrigin)
  if (origin === "https://id.slice.so")
    return [origin, `chrome-extension://${sliceWalletExtensionIds.production}`]
  if (
    (protocol === "http:" || protocol === "https:") &&
    ["localhost", "127.0.0.1", "[::1]"].includes(hostname)
  )
    return [origin, `chrome-extension://${sliceWalletExtensionIds.development}`]
  return origin === "null" ? [] : [origin]
}
