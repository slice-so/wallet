#!/usr/bin/env bash
# The bundler lane check (check-bundler-lanes.ts) on an Anvil chain seeded
# with Slice's Kernel v4 contracts and its own Alto bundler, both on ports the
# system assigns; the run stops them and removes what it wrote when it ends
# (lib/local-chain-run.sh).
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/lib/local-chain-run.sh"

load_env_files
require_tools anvil bun cast forge jq
require_bundler
require_seed_source
start_run

start_chain rpc_url chain --chain-id 31337
seed_chain "${rpc_url}"

log="${run_dir}/bundler.log"
"${alto_bin}" \
  --entrypoints 0x433709009B8330FDa32311DF1C2AFA402eD8D009 \
  --rpc-url "${rpc_url}" \
  --executor-private-keys 0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d \
  --utility-private-key 0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a \
  --safe-mode false --port 0 >"${log}" 2>&1 </dev/null &
await_bundler bundler_url bundler "$!" "${log}"

cd "${sdk_wallet_dir}"
run_step bun --conditions=development scripts/check-bundler-lanes.ts --local \
  --rpc-url "${rpc_url}" --bundler-url "${bundler_url}" "$@"
