#!/usr/bin/env bash
# Recovery on two Anvil chains seeded with Slice's Kernel v4 contracts: by a
# key, by two wallets, and of guardians set up again on one chain
# (recovery-two-chain-e2e.ts); by a phrase, from the chains' logs alone
# (recovery-phrase-two-chain-e2e.ts); then what the recovered passkey's first
# change takes off besides (recovery-eviction-two-chain-e2e.ts). One spec's
# name (`recovery`, `recovery-phrase`, `recovery-eviction`) runs that spec
# alone.
#
# Two chains with different ids, because the subject is one signature that
# more than one chain accepts. The run starts both on ports the system
# assigns, keeps everything it writes in its own temporary directory and
# stops both when it ends (lib/local-chain-run.sh).
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/lib/local-chain-run.sh"

case "${1:-}" in
  "" | recovery | recovery-phrase | recovery-eviction) ;;
  *)
    echo "Unknown spec ${1}: recovery, recovery-phrase or recovery-eviction." >&2
    exit 2
    ;;
esac

load_env_files
require_tools anvil bun cast forge jq
require_seed_source
start_run

# Both chains are rollups (Optimism's and Base's ids): one operation serves
# both. Neither starts with the account.
start_chain rpc_url_a chain-a --chain-id 10
start_chain rpc_url_b chain-b --chain-id 8453

seed_chain "${rpc_url_a}"
seed_chain "${rpc_url_b}"
seed_gas_price_oracle "${rpc_url_a}"
seed_gas_price_oracle "${rpc_url_b}"

cd "${sdk_wallet_dir}"
for spec in recovery recovery-phrase recovery-eviction; do
  [[ -z "${1:-}" || "${1}" == "${spec}" ]] || continue
  run_step bun --conditions=development "scripts/${spec}-two-chain-e2e.ts" \
    "${rpc_url_a}" "${rpc_url_b}"
done
