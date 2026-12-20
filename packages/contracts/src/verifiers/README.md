# Key Verifiers

Stateless, ownerless ERC-7913 verifiers (`IERC7913SignatureVerifier.verify`, returning `0x024ad318` on valid signatures and `0xffffffff` otherwise) for keys without an Ethereum address. Malformed inputs are refused without reverting.

| Verifier | Key format | Signature format | Reference |
| --- | --- | --- | --- |
| **`P256KeyVerifier`** | `x(32) ‖ y(32)` | 64 B WebCrypto (`r ‖ s`) or WebAuthn passkey with UV | [Contracts README](../../README.md#key-verifiers) |
| **`LeanSphincsAdapter`** | `P(20) ‖ root(20)` (40 B) | 6,772 B over the 32 B hash followed by eight zero bytes (110,000 gas budget) | [Below](#leansphincsadapter) |
| **`CompositeKeyVerifier`** | `threshold(1) ‖ count(1) ‖ members ‖ salt` | `threshold` indexed member signatures (nestable) | [Contracts README](../../README.md#key-verifiers) |

## `LeanSphincsAdapter`

ERC-7913 adapter over the leanSPHINCS verifier (`ethereum/lean-sphincs`), which it calls at its one address on every chain. It has the verifier check a signature over the ERC-7913 hash followed by eight zero bytes.

| Property | Value |
| --- | --- |
| **Address** | `0x567C52DC64AE0bcd66AEFfE7ADCa6c7224c08999` (same on every chain) |
| **Deployment** | `script/SeedKernel.s.sol` deploys the adapter on development chains only via canonical CREATE2 (`0x4e59b44847b379578588920cA78FbF26c0B4956C`) with salt `keccak256("slice.kernel.leansphincs-adapter.v1")`. Local chains use `seed:kernel` and staging forks use `seed:wallet`. |
| **Build settings** | `foundry.toml`: solc `0.8.36`, optimizer `1,000,000` runs, EVM `osaka`, `bytecode_hash = "none"` |
| **Verifier** | `evm/asm/main.eas` at [`ethereum/lean-sphincs@8cc0d76`](https://github.com/ethereum/lean-sphincs/tree/8cc0d76056d9a102bb08fd245d96bb08e77b3e0a/evm) (v0.1), at `0x2Fe529737fabbF54Bd0E27995B406a379DC8012F`: `deployments/outside-verifiers.json`'s `leanSphincsVerifier` entry pins its init code and runtime hash, built with Geas v0.3.3 for Shanghai, salt `keccak256("leansphincs.verifier")`, development chains only |
| **Call** | `verify(bytes,bytes,bytes)` takes the public key, message and signature in canonical ABI encoding (7,108 bytes). The adapter accepts only a successful call returning the 32-byte word 1. |
| **Parameters** | `leanSPHINCS:160-v1`, 40 B public key (`P(20) ‖ root(20)`), 6,772 B signature over the 32 B hash followed by eight zero bytes (92,126 gas through the library) |

Another parameter set requires a separate contract at a new address. Any key length ≠ 40 or signature length ≠ 6,772 returns `0xffffffff`, as does a chain without the leanSPHINCS verifier.

### Usage

Via `LeanSphincs.sol` (returns `false` if the adapter or the leanSPHINCS verifier is not deployed on the chain):

```solidity
import {LeanSphincs} from "./LeanSphincs.sol";

bool valid = LeanSphincs.verify(publicKey, hash, signature);
```

Directly via ERC-7913 (ERC-7913 accounts encode a key as `verifierAddress(20) ‖ publicKey(40)`):

```solidity
bytes4 answer = IERC7913SignatureVerifier(0x567C52DC64AE0bcd66AEFfE7ADCa6c7224c08999)
    .verify(abi.encodePacked(publicKey), hash, signature);
bool valid = answer == IERC7913SignatureVerifier.verify.selector;
```

### Tests

`test/LeanSphincs/LeanSphincsVerifier.t.sol` checks:

- A known answer of the leanSPHINCS specification's Python signer (`test/fixtures/leanSphincs.json`), and a refusal where the verifier isn't deployed;
- Fuzzed single-bit flips anywhere in a signature and every invalid key/signature length.

`test/Deployments/OutsideVerifiers.t.sol` checks that the pinned verifier lands at its address and verifies the known answer. CI rebuilds it from its pinned source, compares the bytecode with the manifest's and runs its tests. The other suites sign with the wallet's signer (`@slicekit/wallet`'s `lean-sphincs/signer.wasm`) through recorded answers: from the wallet contracts' directory, `bun test/utils/leanSphincsFixtures.mjs --generate` records them again.
