#!/usr/bin/env bash
# The gate: the shared logic builds, each project's code is the contract's, and its proofs build
# with no sorry or stray axiom (each end theorem's axioms are pinned in its root module).
set -euo pipefail
cd "$(dirname "$0")"
# `bytecode_logic` is the logic that the contracts' projects share; it proves nothing of a contract.
shared=bytecode_logic
joined=weighted_signatures
contracts=(composite_key_verifier p256_key_verifier authorization_revocation_registry weighted_validator)
for project in "$shared" "${contracts[@]}" "$joined"; do
  (
    cd "$project"
    # `Wip/` holds unfinished proofs that no built module imports.
    if grep -rn --include='*.lean' -E '\b(sorry|admit|native_decide|bv_decide|implemented_by|unsafe)\b|^axiom ' \
      --exclude-dir=.lake --exclude-dir=Wip .; then
      echo "$project: forbidden term" >&2
      exit 1
    fi
    if grep -rn --include='*.lean' -E '^import .*Wip' --exclude-dir=.lake .; then
      echo "$project: a module imports Wip" >&2
      exit 1
    fi
  )
done
# Every module of the shared logic, through its root `BytecodeLogic.lean`.
(cd "$shared" && lake build)
for project in "${contracts[@]}"; do
  (
    cd "$project"
    ./check-contract.sh
    lake build
  )
done
# The joined proofs use the three checked runtimes and introduce no further bytecode.
(cd "$joined" && lake build)
