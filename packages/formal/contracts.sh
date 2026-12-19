# Sourced: `wallet_contracts` prints the wallet contracts' folder, beside this folder wherever it is
# built: packages/contracts/wallet in the monorepo (this folder is packages/formal/wallet/), and
# packages/contracts where this folder is packages/formal/, the public repository's layout.
wallet_contracts() {
  local here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for candidate in "$here/../../contracts/wallet" "$here/../contracts"; do
    if [[ -f "$candidate/src/verifiers/CompositeKeyVerifier.sol" ]]; then
      (cd "$candidate" && pwd)
      return
    fi
  done
  echo "No wallet contracts beside $here" >&2
  return 1
}
