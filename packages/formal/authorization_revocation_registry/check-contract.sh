#!/usr/bin/env bash
# Fails when the wallet contracts' AuthorizationRevocationRegistry no longer compiles to the
# runtime bytecode the proofs run (`CONTRACT`: the contract, then its runtime bytecode's
# Keccak-256), or when `CODE_NAT` and `CODE_HASH` in `AuthorizationRevocationRegistry/Code.lean`
# are not those bytes and that hash. A comment changes nothing (the build keeps no metadata
# hash); a change to the code fails here until the proofs and `CONTRACT` follow it.
set -euo pipefail
cd "$(dirname "$0")"
source ../contracts.sh
contracts="$(wallet_contracts)"
contract="$(sed -n 1p CONTRACT)"
expected="$(sed -n 2p CONTRACT)"
bytecode="$(cd "$contracts" && forge inspect "$contract" deployedBytecode | tr -d '\n')"
actual="$(cast keccak "$bytecode")"
if [[ "$actual" != "$expected" ]]; then
  echo "$contract compiles to $actual, not the $expected the proofs run" >&2
  exit 1
fi
# The hexadecimal literal of `CODE_NAT`, on the line after its definition.
lean_code="0x$(sed -n '/^def CODE_NAT : Nat :=$/{n;p;}' AuthorizationRevocationRegistry/Code.lean | tr -d ' ' | sed 's/^0x//')"
if [[ "$(tr 'A-F' 'a-f' <<<"$lean_code")" != "$(tr 'A-F' 'a-f' <<<"$bytecode")" ]]; then
  echo "CODE_NAT in Code.lean is not the runtime bytecode of $contract" >&2
  exit 1
fi
lean_hash="$(sed -n 's/^def CODE_HASH : Nat := \(0x[0-9a-fA-F]*\)$/\1/p' AuthorizationRevocationRegistry/Code.lean)"
if [[ "$lean_hash" != "$expected" ]]; then
  echo "CODE_HASH in Code.lean is $lean_hash, not $expected" >&2
  exit 1
fi
check_deployments "$contracts" "$contract" "$lean_hash"
echo "$contract: the proofs' bytecode ($expected)"
