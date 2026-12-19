#!/usr/bin/env bash
# Run in one Lake project, before building even files its root does not import.
set -euo pipefail
project=${PWD##*/}
# `Wip/` holds unfinished proofs that no built module imports.
if grep -rn --include='*.lean' -E '\b(sorry|admit|native_decide|bv_decide|implemented_by|unsafe)\b|^[[:space:]]*axiom[[:space:]]+' \
  --exclude-dir=.lake --exclude-dir=Wip .; then
  echo "$project: forbidden term" >&2
  exit 1
fi
if grep -rn --include='*.lean' -E '^[[:space:]]*import[[:space:]]+.*Wip' --exclude-dir=.lake .; then
  echo "$project: a module imports Wip" >&2
  exit 1
fi
if (( $# )); then exec "$@"; fi
