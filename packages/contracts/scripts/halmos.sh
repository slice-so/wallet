#!/usr/bin/env bash
# Runs Halmos over the wallet's symbolic tests (packages/contracts/test/symbolic) and passes its arguments on.
# Halmos is a Python tool, pinned below: `python3 -m pip install halmos==0.3.3`, or set HALMOS to
# its binary. HALMOS_BUILD_DIR, under packages/contracts/ (cache/halmos by default), keeps one run's build
# apart from another's.
set -euo pipefail

version="0.3.3"
halmos="${HALMOS:-halmos}"
if ! command -v "$halmos" >/dev/null 2>&1; then
  echo "halmos not found: python3 -m pip install halmos==$version, or set HALMOS" >&2
  exit 1
fi
found="$("$halmos" --version)"
if [ "$found" != "halmos $version" ]; then
  echo "halmos $version required, found $found" >&2
  exit 1
fi

cd "$(dirname "$0")/.."
build="${HALMOS_BUILD_DIR:-cache/halmos}"
export FOUNDRY_PROFILE=halmos FOUNDRY_OUT="$build/out" FOUNDRY_CACHE_PATH="$build/cache"
exec "$halmos" --root . --forge-build-out "$build/out" "$@"
