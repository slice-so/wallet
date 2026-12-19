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

# CodeHash.lean checks CODE_HASH for the plain runtimes. WeightedValidator's
# CODE_HASH is the template's, so compare the manifest with its codeWith guards.
check_deployments() {
  python3 - "$1/deployments/addresses.json" "${2##*:}" "$3" <<'PYTHON'
import json
from pathlib import Path
import re
import sys

manifest = json.loads(Path(sys.argv[1]).read_text())
contract, code_hash = sys.argv[2:]
key = contract[0].lower() + contract[1:]
chains = manifest["chains"]
if not chains:
    sys.exit("No chains in addresses.json")

if contract == "WeightedValidator":
    lean = Path("WeightedValidator/CodeHash.lean").read_text()
    address = re.findall(
        r"^private def validatorAddress : Address := Address.ofNat (0x[0-9a-fA-F]{40})$", lean, re.M)
    if address != [manifest["contracts"][key]["address"]]:
        sys.exit("WeightedValidator address in CodeHash.lean differs from addresses.json")
    expected = dict(re.findall(r"^#guard matchesDeployment (\d+) (0x[0-9a-fA-F]{64})$", lean, re.M))
    for chain_id in expected.keys() - chains.keys():
        sys.exit(f"WeightedValidator guard for chain {chain_id} has no chain in addresses.json")
else:
    expected = dict.fromkeys(chains, code_hash)

for chain_id, chain in chains.items():
    deployed = chain["runtimeCodeHashes"][key]
    if deployed is None:
        continue
    if str(chain["chainId"]) != chain_id:
        sys.exit(f"Chain {chain_id} has a different chainId in addresses.json")
    if chain_id not in expected:
        sys.exit(f"{contract} on chain {chain_id}: missing deployment guard in CodeHash.lean")
    if deployed != expected[chain_id]:
        sys.exit(f"{contract} on chain {chain_id}: addresses.json has {deployed}, Lean has {expected[chain_id]}")
PYTHON
}
