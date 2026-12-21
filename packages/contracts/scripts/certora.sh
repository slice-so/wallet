#!/usr/bin/env bash
# Run all wallet specs locally, or name contracts before the prover options.
set -euo pipefail

version=8.22.0
export CERTORA="${CERTORA:-$HOME/.local/share/certora/$version}"
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@21}"
export PATH="$HOME/.local/share/certora/venv/bin:$JAVA_HOME/bin:$HOME/.local/share/certora/bin:$CERTORA:$HOME/.svm/0.8.36:$PATH"
export JAVA_TOOL_OPTIONS=-Djava.awt.headless=true
unset CERTORAKEY
jar="$CERTORA/emv.jar"
if [[ ! -x "$CERTORA/certoraRun.py" || ! -f "$jar" ]] ||
   ! unzip -p "$jar" certora-version.properties | tr -d '\r' | grep -Fxq "git.last.tag=$version"; then
  echo "Local prover $version required. Set CERTORA to its installation directory." >&2
  exit 1
fi

cd "$(dirname "$0")/.."
confs=()
while [[ $# -gt 0 && $1 != -* ]]; do
  name="${1##*/}"
  conf="certora/confs/${name%.conf}.conf"
  [[ -f "$conf" ]] || { echo "Unknown wallet spec: $1" >&2; exit 1; }
  confs+=("$conf")
  shift
done
if [[ ${#confs[@]} == 0 ]]; then confs=(certora/confs/*.conf); fi
for arg in "$@"; do
  case "$arg" in
    --server*|--jar*|*.conf) echo "Only local wallet verification is supported" >&2; exit 1 ;;
  esac
done

result=0
for conf in "${confs[@]}"; do
  echo "Running $conf"
  "$CERTORA/certoraRun.py" "$conf" --jar "$jar" "$@" || result=1
done
exit "$result"
