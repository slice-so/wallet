#!/usr/bin/env bash
# Run ZeroDev's Certora suite locally at the Kernel commit in addresses.json,
# using the release manifest's Foundry settings or the original conf settings.
# From the repository root: bun run contracts:certora:kernel [--upstream | --prover-inlining] [conf ...] [--rule name ...]
# Set PROVER_LOCK to an absolute directory path to share the prover. Timeouts are in seconds.
set -euo pipefail

cd "$(dirname "$0")/.."
commit="$(jq -er '.kernelRelease.commit | select(test("^[0-9a-f]{40}$"))' deployments/addresses.json)"
release="$(jq -er '.kernelRelease.version | select(test("^v[0-9]+[.][0-9]+[.][0-9]+$"))' deployments/addresses.json)"
manifest="deployments/kernel-$release.json"
solc_version="$(jq -er '.foundry.solc_version' "$manifest")"

version=8.22.0
export CERTORA="${CERTORA:-$HOME/.local/share/certora/$version}"
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@21}"
export PATH="$HOME/.local/share/certora/venv/bin:$JAVA_HOME/bin:$HOME/.local/share/certora/bin:$CERTORA:$HOME/.svm/$solc_version:$PATH"
export JAVA_TOOL_OPTIONS=-Djava.awt.headless=true
unset CERTORAKEY
jar="$CERTORA/emv.jar"
solc="$HOME/.svm/$solc_version/solc-$solc_version"
if [[ ! -x "$CERTORA/certoraRun.py" || ! -f "$jar" ]] ||
   ! unzip -p "$jar" certora-version.properties | tr -d '\r' | grep -Fxq "git.last.tag=$version"; then
  echo "Local prover $version required. Set CERTORA to its installation directory." >&2
  exit 1
fi
if [[ ! -x "$solc" ]] || ! "$solc" --version | grep -Fq "Version: $solc_version+"; then
  echo "Expected solc $solc_version at $solc" >&2
  exit 1
fi
if ! timer="$(command -v timeout || command -v gtimeout)"; then
  echo "Install coreutils for timeout or gtimeout" >&2
  exit 1
fi
lock="${PROVER_LOCK:-}"
if [[ -n "$lock" && ( "$lock" != /* || ! -w "$(dirname "$lock")" || ( -e "$lock" && ! -d "$lock" ) ) ]]; then
  echo "Invalid prover lock path: $lock" >&2
  exit 1
fi

# Both modes resolve upstream's "solc" to the release compiler.
compiler=(--solc "$solc")
if [[ ${1:-} == --upstream ]]; then
  shift
  echo "Using upstream conf settings with solc $solc_version"
else
  settings="$(jq -er --arg release "$release" '
    select(.version == $release) | .foundry |
    select((.optimizer | type) == "boolean" and (.via_ir | type) == "boolean" and
           (.optimizer_runs | type) == "number" and (.evm_version | length) > 0) |
    [.optimizer, .optimizer_runs, .evm_version, .via_ir] | @tsv
  ' "$manifest")" || { echo "Invalid build settings in $manifest" >&2; exit 1; }
  IFS=$'\t' read -r optimize runs evm via_ir <<<"$settings"
  compiler+=(--solc_evm_version "$evm")
  if [[ "$optimize" == true ]]; then compiler+=(--solc_optimize "$runs"); fi
  # Keep Solidity's inlining unless the prover needs to match internal summaries.
  if [[ ${1:-} == --prover-inlining ]]; then
    shift
  elif [[ "$optimize" == true ]]; then
    compiler+=(--strict_solc_optimizer)
  fi
  if [[ "$via_ir" == true ]]; then compiler+=(--solc_via_ir); fi
  echo "Using $manifest (solc $solc_version, optimizer $optimize, runs $runs, EVM $evm, via IR $via_ir)"
fi

cache=".kernel-certora/$commit"
if [[ ! -d "$cache/.git" ]]; then git init --quiet "$cache"; fi
cd "$cache"
if ! git rev-parse --verify --quiet HEAD >/dev/null; then
  git fetch --quiet --depth 1 https://github.com/zerodevapp/kernel.git "$commit"
  git checkout --quiet --detach "$commit"
fi
# The local prover leaves untracked emv-* reports at the checkout root.
changes="$(git status --porcelain -- . ':(exclude,glob)emv-*/**')"
if [[ "$(git rev-parse HEAD)" != "$commit" || -n "$changes" ]]; then
  echo "Expected a clean Kernel checkout at $commit" >&2
  exit 1
fi

confs=()
while [[ $# -gt 0 && $1 != -* ]]; do
  name="${1##*/}"
  conf="certora/conf/${name%.conf}.conf"
  [[ -f "$conf" ]] || { echo "Unknown Kernel spec: $1" >&2; exit 1; }
  confs+=("$conf")
  shift
done
if [[ ${#confs[@]} == 0 ]]; then confs=(certora/conf/*.conf); fi
if (( $# > 0 )) && [[ $1 != --rule || $# -lt 2 ]]; then
  echo "Expected --rule name ..." >&2
  exit 1
fi
for arg in "$@"; do
  case "$arg" in
    --rule) ;;
    -*|*.conf) echo "Invalid rule: $arg" >&2; exit 1 ;;
  esac
done

smt="${SMT_TIMEOUT:-300}"
global="${GLOBAL_TIMEOUT:-1200}"
wall="${WALL_TIMEOUT:-1320}"
heap="${JVM_HEAP:-8g}"
processors="${JVM_PROCESSORS:-4}"
for value in "$smt" "$global" "$wall" "$processors"; do
  [[ $value =~ ^[1-9][0-9]*$ ]] || { echo "Expected a positive integer: $value" >&2; exit 1; }
done
[[ $heap =~ ^[1-9][0-9]*[kKmMgG]?$ ]] || { echo "Invalid JVM heap: $heap" >&2; exit 1; }
echo "Timeouts (s): SMT $smt, global $global, wall $wall. JVM: heap $heap, processors $processors"

result=0
for ((i = 0; i < ${#confs[@]}; i++)); do
  conf="${confs[i]}"
  if [[ -n "$lock" ]]; then
    # Give other waiters two polling intervals before trying again.
    if (( i > 0 )); then sleep 60; fi
    until mkdir "$lock" 2>/dev/null; do sleep 30; done
    trap 'rmdir "$lock"' EXIT
  fi
  echo "Running $conf at $commit" "$@"
  status=0
  "$timer" -k 30s "${wall}s" "$CERTORA/certoraRun.py" "$conf" --jar "$jar" "${compiler[@]}" \
    --java_args " -Xmx$heap -XX:ActiveProcessorCount=$processors" \
    --smt_timeout "$smt" --global_timeout "$global" "$@" 2>&1 |
    sed -E '/Verifier run command:|[[:space:]]-jar[[:space:]]|while running:|^Executing:|^Failed to run /d' || status=$?
  if [[ -n "$lock" ]]; then
    rmdir "$lock"
    trap - EXIT
  fi
  if (( status != 0 )); then
    echo "$conf exited with status $status" >&2
    result=1
  fi
done
exit "$result"
