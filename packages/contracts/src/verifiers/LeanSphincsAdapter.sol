// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC7913SignatureVerifier} from "../interfaces/IERC7913SignatureVerifier.sol";

/// @dev The leanSPHINCS verifier (`ethereum/lean-sphincs` at e03316d, `evm/src/LeanSphincs.sol`).
interface ILeanSphincs {
    function verify(bytes32 p, bytes32 root, bytes32 m0, bytes32 m1, bytes calldata signature)
        external
        pure
        returns (bool);
}

/// @title LeanSphincsAdapter
/// @author jacopo.eth
/// @notice ERC-7913 adapter for the leanSPHINCS verifier (`ethereum/lean-sphincs` at e03316d). Verifies a 36-byte
///         key's 5,646-byte signature over the ERC-7913 hash followed by four zero bytes.
contract LeanSphincsAdapter is IERC7913SignatureVerifier {
    /// @dev The leanSPHINCS verifier, deployed from `deployments/outside-verifiers.json`'s pinned init code.
    ILeanSphincs internal constant LEAN_SPHINCS = ILeanSphincs(0xfB5c25BACBB63A7fB4D89c1B01EC41d04706D15C);

    /// @inheritdoc IERC7913SignatureVerifier
    function verify(bytes calldata key, bytes32 hash, bytes calldata signature) external view returns (bytes4) {
        if (key.length != 36 || signature.length != 5646) return 0xffffffff;
        // The verifier takes each 18-byte half of the key left-aligned in its own zero-padded word.
        (bool success, bytes memory result) = address(LEAN_SPHINCS)
            .staticcall(
                abi.encodeCall(ILeanSphincs.verify, (bytes18(key[:18]), bytes18(key[18:]), hash, bytes32(0), signature))
            );
        return success && result.length == 32 && bytes32(result) == bytes32(uint256(1))
            ? IERC7913SignatureVerifier.verify.selector
            : bytes4(0xffffffff);
    }
}
