#!/usr/bin/env bash
# Fails when the wallet contracts' WeightedValidator no longer compiles to the runtime bytecode
# the proofs run (`CONTRACT`: the contract, then its runtime bytecode's Keccak-256), or when
# `CODE_NAT` and `CODE_HASH` in `WeightedValidator/Code.lean` are not those bytes and that hash.
# A comment changes nothing (the build keeps no metadata hash); a change to the code fails here
# until the proofs and `CONTRACT` follow it.
set -euo pipefail
cd "$(dirname "$0")"
source ../contracts.sh
contracts="$(wallet_contracts)"
contract="$(sed -n 1p CONTRACT)"
expected="$(sed -n 2p CONTRACT)"
# Build both artifacts together so the inherited declarations and references share AST ids.
(cd "$contracts" && forge build --ast src/validators/WeightedValidator.sol)
bytecode="$(cd "$contracts" && forge inspect --ast "$contract" deployedBytecode | tr -d '\n')"
actual="$(cast keccak "$bytecode")"
if [[ "$actual" != "$expected" ]]; then
  echo "$contract compiles to $actual, not the $expected the proofs run" >&2
  exit 1
fi
# The hexadecimal literal of `CODE_NAT`, on the line after its definition.
lean_code="0x$(sed -n '/^def CODE_NAT : Nat :=$/{n;p;}' WeightedValidator/Code.lean | tr -d ' ' | sed 's/^0x//')"
if [[ "$(tr 'A-F' 'a-f' <<<"$lean_code")" != "$(tr 'A-F' 'a-f' <<<"$bytecode")" ]]; then
  echo "CODE_NAT in Code.lean is not the runtime bytecode of $contract" >&2
  exit 1
fi
lean_hash="$(sed -n 's/^def CODE_HASH : Nat := \(0x[0-9a-fA-F]*\)$/\1/p' WeightedValidator/Code.lean)"
if [[ "$lean_hash" != "$expected" ]]; then
  echo "CODE_HASH in Code.lean is $lean_hash, not $expected" >&2
  exit 1
fi
python3 - "$contracts/out" "$bytecode" <<'PYTHON'
import json
from pathlib import Path
import re
import sys

out = Path(sys.argv[1])
runtime = json.loads((out / "WeightedValidator.sol/WeightedValidator.json").read_text())["deployedBytecode"]
ast = json.loads((out / "EIP712.sol/EIP712.json").read_text())["ast"]
names = {str(node["id"]): node["name"] for contract in ast["nodes"]
         if contract.get("name") == "EIP712" for node in contract["nodes"]
         if node.get("mutability") == "immutable"}
refs = {names[key]: value for key, value in runtime["immutableReferences"].items()}
lean = Path("WeightedValidator/Code.lean").read_text()
expected = {"_" + name: [{"start": int(offset), "length": 32}] for name, offset in
            re.findall(r"^def (cached\w+)Offset : Nat := (\d+)$", lean, re.M)}
if runtime["object"] != sys.argv[2] or len(expected) != 5 or refs != expected:
    sys.exit(f"WeightedValidator immutable references differ: {refs} vs {expected}")
PYTHON
check_deployments "$contracts" "$contract" "$lean_hash"
echo "$contract: the proofs' bytecode ($expected)"
