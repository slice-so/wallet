# Key Verifiers

Stateless, ownerless ERC-7913 verifiers (`IERC7913SignatureVerifier.verify`, returning `0x024ad318` on valid signatures and `0xffffffff` otherwise) for keys without an Ethereum address. Malformed inputs are refused without reverting.

| Verifier | Key format | Signature format | Reference |
| --- | --- | --- | --- |
| **`P256KeyVerifier`** | `x(32) ‖ y(32)` | 64 B WebCrypto (`r ‖ s`) or WebAuthn passkey with UV | [Contracts README](../../README.md#key-verifiers) |
| **`LeanSphincsAdapter`** | `P(18) ‖ root(18)` (36 B) | 5,646 B over the 32 B hash followed by four zero bytes (~110,000 gas) | [Below](#leansphincsadapter) |
| **`CompositeKeyVerifier`** | `threshold(1) ‖ count(1) ‖ members ‖ salt` | `threshold` indexed member signatures (nestable) | [Contracts README](../../README.md#key-verifiers) |

## `LeanSphincsAdapter`

ERC-7913 adapter over the leanSPHINCS verifier (`ethereum/lean-sphincs`), which it calls at its one address on every chain. It has the verifier check a signature over the ERC-7913 hash followed by four zero bytes.

| Property | Value |
| --- | --- |
| **Address** | `0x5599f306ad5897a92309c9673FC55EB94514b39B` (same on every chain) |
| **Deployment** | `script/DeploySliceWalletContracts.s.sol` via canonical CREATE2 (`0x4e59b44847b379578588920cA78FbF26c0B4956C`), salt `keccak256("slice.kernel.leansphincs-adapter.v1")`. Held back on production chains until the leanSPHINCS verifier's audit; local and staging chains get it from `seed:wallet` (`script/SeedKernel.s.sol`) |
| **Build settings** | `foundry.toml`: solc `0.8.36`, optimizer `1,000,000` runs, EVM `osaka`, `bytecode_hash = "none"` |
| **Verifier** | `evm/src/LeanSphincs.sol` at [`ethereum/lean-sphincs@1758c48`](https://github.com/ethereum/lean-sphincs/tree/1758c48e152ca22317b8e680242301505db44a19/evm), at `0x832B6B8966EA0626e5cE798F3F478D6A19b66Bf2`: `deployments/outside-verifiers.json`'s `leanSphincsVerifier` entry pins its init code, built with its own `foundry.toml` (solc `0.8.39`, Cancun, via IR, `1,000,000` runs), salt `keccak256("leansphincs.verifier")`, development chains alone until its audit |
| **Parameters** | 36 B public key (`P(18) ‖ root(18)`), 5,646 B signature over the 32 B hash followed by four zero bytes (~110,000 gas/verification) |

Another parameter set requires a separate contract at a new address. Any key length ≠ 36 or signature length ≠ 5,646 returns `0xffffffff`, as does a chain without the leanSPHINCS verifier.

### Usage

Via `LeanSphincs.sol` (returns `false` if the adapter or the leanSPHINCS verifier is not deployed on the chain):

```solidity
import {LeanSphincs} from "./LeanSphincs.sol";

bool valid = LeanSphincs.verify(publicKey, hash, signature);
```

Directly via ERC-7913 (ERC-7913 accounts encode a key as `verifierAddress(20) ‖ publicKey(36)`):

```solidity
bytes4 answer = IERC7913SignatureVerifier(0x5599f306ad5897a92309c9673FC55EB94514b39B)
    .verify(abi.encodePacked(publicKey), hash, signature);
bool valid = answer == IERC7913SignatureVerifier.verify.selector;
```

### Tests

`test/LeanSphincs/LeanSphincsVerifier.t.sol` checks:

- A known answer of the leanSPHINCS specification's Python signer (`test/fixtures/leanSphincs.json`), and a refusal where the verifier isn't deployed;
- Fuzzed single-bit flips anywhere in a signature and every invalid key/signature length.

`test/Deployments/OutsideVerifiers.t.sol` checks that the pinned verifier lands at its address and verifies the known answer. CI rebuilds it from its pinned source, compares the bytecode with the manifest's and runs its tests. The other suites sign with the wallet's signer (`@slicekit/wallet`'s `lean-sphincs/signer.wasm`) through recorded answers: from the wallet contracts' directory, `bun test/utils/leanSphincsFixtures.mjs --generate` records them again.
